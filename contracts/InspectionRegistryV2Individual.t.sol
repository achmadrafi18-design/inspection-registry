// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {InspectionRegistryV2} from "./InspectionRegistryV2.sol";
import {VmWeek10} from "./InspectionRegistryV2.t.sol";

/// Perubahan individual minggu ke-10 — Pilihan C: pemulihan hak vendor.
///
/// Expected behavior (ditulis sebelum coding):
/// 1. Admin mencabut VENDOR_ROLE -> vendor gagal submit ID baru
///    (AccessControlUnauthorizedAccount(vendor, VENDOR_ROLE)).
/// 2. Admin memberi VENDOR_ROLE lagi -> vendor berhasil submit ID baru.
/// 3. Record lama milik vendor tidak berubah selama revoke/regrant role.
/// 4. Hanya DEFAULT_ADMIN_ROLE yang boleh memberi kembali role; vendor maupun
///    regulator tidak bisa (error membawa role 0x00 = DEFAULT_ADMIN_ROLE).
/// 5. Memulihkan role TIDAK memulihkan inspeksi yang sudah REVOKED:
///    role = hak aksi ke depan, status = fakta historis per record.
contract InspectionRegistryV2IndividualTest {
    VmWeek10 constant vm = VmWeek10(address(uint160(uint256(keccak256("hevm cheat code")))));

    InspectionRegistryV2 registry;
    address constant VENDOR = address(0xBEEF);
    address constant REGULATOR = address(0xCAFE);
    bytes32 constant ID = keccak256("LIFT-01");
    bytes32 constant ID_2 = keccak256("LIFT-02");
    bytes32 constant EVIDENCE = keccak256("report-v1");
    bytes32 constant EVIDENCE_2 = keccak256("report-lift-02");
    bytes32 constant REASON = keccak256("inspection-invalid");
    bytes32 constant VENDOR_ROLE = keccak256("VENDOR_ROLE");
    bytes32 constant DEFAULT_ADMIN_ROLE = 0x00;

    function setUp() public {
        vm.warp(1000);
        registry = new InspectionRegistryV2(address(this), REGULATOR);
        registry.grantRole(VENDOR_ROLE, VENDOR);
    }

    function _snapshot(bytes32 id) internal view returns (bytes32) {
        (address v, bytes32 e, InspectionRegistryV2.Status s, uint64 t) = registry.records(id);
        return keccak256(abi.encode(v, e, s, t, registry.revocationReasons(id)));
    }

    function _unauthorized(address caller, bytes32 role) internal pure returns (bytes memory) {
        return abi.encodeWithSignature(
            "AccessControlUnauthorizedAccount(address,bytes32)", caller, role
        );
    }

    function _expectError(bool ok, bytes memory actual, bytes memory expected) internal pure {
        require(!ok, "call should revert");
        require(keccak256(actual) == keccak256(expected), "wrong error data");
    }

    /// Positif: revoke role -> submit gagal -> regrant -> submit ID baru berhasil,
    /// record lama tetap identik.
    function testRegrantedVendorCanSubmitNewIdWithoutTouchingHistory() public {
        vm.prank(VENDOR);
        registry.submit(ID, EVIDENCE);
        bytes32 oldRecord = _snapshot(ID);

        registry.revokeRole(VENDOR_ROLE, VENDOR);
        vm.warp(2000);
        vm.prank(VENDOR);
        (bool ok, bytes memory data) = address(registry).call(
            abi.encodeCall(registry.submit, (ID_2, EVIDENCE_2))
        );
        _expectError(ok, data, _unauthorized(VENDOR, VENDOR_ROLE));

        registry.grantRole(VENDOR_ROLE, VENDOR);
        require(registry.hasRole(VENDOR_ROLE, VENDOR), "role not restored");
        vm.prank(VENDOR);
        registry.submit(ID_2, EVIDENCE_2);

        (address vendor2, bytes32 evidence2, InspectionRegistryV2.Status status2, uint64 time2) =
            registry.records(ID_2);
        require(vendor2 == VENDOR, "wrong new vendor");
        require(evidence2 == EVIDENCE_2, "wrong new evidence");
        require(status2 == InspectionRegistryV2.Status.SUBMITTED, "new record not submitted");
        require(time2 == 2000, "wrong new timestamp");
        require(_snapshot(ID) == oldRecord, "old record changed");
    }

    /// Negatif: setelah role dicabut, vendor sendiri maupun regulator tidak bisa
    /// memberi kembali VENDOR_ROLE; membership tetap false.
    function testNonAdminCannotRegrantVendorRole() public {
        registry.revokeRole(VENDOR_ROLE, VENDOR);

        vm.prank(VENDOR);
        (bool ok, bytes memory data) = address(registry).call(
            abi.encodeCall(registry.grantRole, (VENDOR_ROLE, VENDOR))
        );
        _expectError(ok, data, _unauthorized(VENDOR, DEFAULT_ADMIN_ROLE));

        vm.prank(REGULATOR);
        (ok, data) = address(registry).call(
            abi.encodeCall(registry.grantRole, (VENDOR_ROLE, VENDOR))
        );
        _expectError(ok, data, _unauthorized(REGULATOR, DEFAULT_ADMIN_ROLE));

        require(!registry.hasRole(VENDOR_ROLE, VENDOR), "role restored by non-admin");
    }

    /// Batas desain: memulihkan role tidak "menghidupkan" inspeksi REVOKED dan
    /// tidak membuka jalan untuk submit ulang ID yang sama.
    function testRegrantDoesNotRestoreRevokedInspection() public {
        vm.prank(VENDOR);
        registry.submit(ID, EVIDENCE);
        vm.prank(REGULATOR);
        registry.approve(ID);
        vm.prank(REGULATOR);
        registry.revoke(ID, REASON);
        bytes32 revokedRecord = _snapshot(ID);

        registry.revokeRole(VENDOR_ROLE, VENDOR);
        registry.grantRole(VENDOR_ROLE, VENDOR);

        vm.prank(VENDOR);
        (bool ok, bytes memory data) = address(registry).call(
            abi.encodeCall(registry.submit, (ID, keccak256("report-v2")))
        );
        _expectError(ok, data, abi.encodeWithSelector(
            InspectionRegistryV2.InvalidStatus.selector,
            ID, InspectionRegistryV2.Status.NONE, InspectionRegistryV2.Status.REVOKED
        ));
        require(_snapshot(ID) == revokedRecord, "revoked record changed");
    }
}
