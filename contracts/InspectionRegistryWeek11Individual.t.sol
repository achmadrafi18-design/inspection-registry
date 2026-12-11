// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {InspectionRegistryV2} from "./InspectionRegistryV2.sol";
import {VmWeek10} from "./InspectionRegistryV2.t.sol";

/// Regression test individual minggu ke-11 (test-driven correction).
///
/// Temuan review: dua mutasi lolos dari seluruh 35 test (28 acuan + V1 + individual
/// minggu 10), lihat bukti/minggu-11/07 dan 08:
///   M3 — `onlyRole(REGULATOR_ROLE)` dihapus dari `revoke`: tidak ada test yang
///        memanggil revoke dengan caller tanpa role regulator.
///   M4 — `InspectionSubmitted` mencatat evidenceHash salah: tidak ada test yang
///        memeriksa log dari `submit`.
contract InspectionRegistryWeek11IndividualTest {
    VmWeek10 constant vm = VmWeek10(address(uint160(uint256(keccak256("hevm cheat code")))));

    InspectionRegistryV2 registry;
    address constant VENDOR = address(0xBEEF);
    address constant REGULATOR = address(0xCAFE);
    address constant STRANGER = address(0xBAD);
    bytes32 constant VR = keccak256("VENDOR_ROLE");
    bytes32 constant RR = keccak256("REGULATOR_ROLE");
    bytes32 constant ID = keccak256("LIFT-01");
    bytes32 constant EVIDENCE = keccak256("report-v1");
    bytes32 constant REASON = keccak256("inspection-invalid");

    function setUp() public {
        vm.warp(1000);
        registry = new InspectionRegistryV2(address(this), REGULATOR);
        registry.grantRole(VR, VENDOR);
    }

    function _snapshot(bytes32 id) internal view returns (bytes32) {
        (address v, bytes32 e, InspectionRegistryV2.Status s, uint64 t) = registry.records(id);
        return keccak256(abi.encode(v, e, s, t, registry.revocationReasons(id)));
    }

    function _approved() internal {
        vm.prank(VENDOR); registry.submit(ID, EVIDENCE);
        vm.prank(REGULATOR); registry.approve(ID);
    }

    function _unauthorized(address caller, bytes32 role) internal pure returns (bytes memory) {
        return abi.encodeWithSignature(
            "AccessControlUnauthorizedAccount(address,bytes32)", caller, role
        );
    }

    /// Requirement: hanya regulator aktif yang boleh mencabut inspeksi APPROVED.
    /// State APPROVED dan reason valid sengaja disiapkan agar kegagalan hanya bisa
    /// berasal dari guard role, bukan dari atStatus atau EmptyReason.
    function testVendorAndStrangerCannotRevokeApproved() public {
        _approved();
        bytes32 beforeRecord = _snapshot(ID);
        vm.warp(2000);

        address[2] memory callers = [VENDOR, STRANGER];
        for (uint256 i = 0; i < callers.length; i++) {
            vm.recordLogs();
            vm.prank(callers[i]);
            (bool ok, bytes memory data) = address(registry).call(
                abi.encodeCall(registry.revoke, (ID, REASON))
            );
            require(!ok, "non-regulator revoked");
            require(keccak256(data) == keccak256(_unauthorized(callers[i], RR)), "wrong error");
            require(vm.getRecordedLogs().length == 0, "unexpected log");
            require(_snapshot(ID) == beforeRecord, "record or reason changed");
        }
        (,, InspectionRegistryV2.Status status,) = registry.records(ID);
        require(status == InspectionRegistryV2.Status.APPROVED, "status changed");
    }

    /// Requirement: event submit menjadi bukti bagi indexer, jadi isinya harus sama
    /// dengan storage: ID, vendor, evidenceHash, lalu transisi NONE -> SUBMITTED.
    function testSubmitEmitsExactInspectionSubmittedEvent() public {
        vm.recordLogs();
        vm.prank(VENDOR);
        registry.submit(ID, EVIDENCE);
        VmWeek10.Log[] memory logs = vm.getRecordedLogs();

        require(logs.length == 2, "expected two submit logs");

        require(logs[0].emitter == address(registry), "wrong emitter");
        require(logs[0].topics.length == 3, "wrong topic count");
        require(logs[0].topics[0] == keccak256("InspectionSubmitted(bytes32,address,bytes32)"), "wrong event");
        require(logs[0].topics[1] == ID, "wrong id");
        require(logs[0].topics[2] == bytes32(uint256(uint160(VENDOR))), "wrong vendor");
        require(abi.decode(logs[0].data, (bytes32)) == EVIDENCE, "wrong logged evidence");

        require(logs[1].topics[0] == keccak256("StatusChanged(bytes32,uint8,uint8,address)"), "wrong status event");
        require(logs[1].topics[1] == ID, "wrong status id");
        require(logs[1].topics[2] == bytes32(uint256(uint160(VENDOR))), "wrong actor");
        (uint8 from, uint8 to) = abi.decode(logs[1].data, (uint8, uint8));
        require(from == 0 && to == 1, "wrong transition");

        (, bytes32 stored,,) = registry.records(ID);
        require(stored == abi.decode(logs[0].data, (bytes32)), "event differs from storage");
    }
}
