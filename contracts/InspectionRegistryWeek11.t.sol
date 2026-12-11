// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {InspectionRegistryV2} from "./InspectionRegistryV2.sol";
import {VmWeek10} from "./InspectionRegistryV2.t.sol";

contract InspectionRegistryWeek11Test {
    VmWeek10 constant vm = VmWeek10(address(uint160(uint256(keccak256("hevm cheat code")))));

    InspectionRegistryV2 registry;
    address constant VENDOR = address(0xBEEF);
    address constant REGULATOR = address(0xCAFE);
    bytes32 constant VR = keccak256("VENDOR_ROLE");
    bytes32 constant RR = keccak256("REGULATOR_ROLE");
    bytes32 constant ID = keccak256("LIFT-01");
    bytes32 constant EVIDENCE = keccak256("report-v1");
    bytes32 constant REASON = keccak256("inspection-invalid");

    function setUp() public { vm.warp(1000); _fresh(); }

    function _fresh() internal {
        registry = new InspectionRegistryV2(address(this), REGULATOR);
        registry.grantRole(VR, VENDOR);
    }

    function _submit(bytes32 id, bytes32 evidence) internal {
        vm.prank(VENDOR); registry.submit(id, evidence);
    }

    function _approve(bytes32 id) internal {
        vm.prank(REGULATOR); registry.approve(id);
    }

    function _snapshot(bytes32 id) internal view returns (bytes32) {
        (address v, bytes32 e, InspectionRegistryV2.Status s, uint64 t) = registry.records(id);
        return keccak256(abi.encode(v, e, s, t, registry.revocationReasons(id)));
    }

    function _error(bool ok, bytes memory actual, bytes memory expected) internal pure {
        require(!ok, "call should revert");
        require(keccak256(actual) == keccak256(expected), "wrong error");
    }

    function testConstructorRejectsZeroAdmin() public {
        try new InspectionRegistryV2(address(0), REGULATOR) {
            revert("zero admin accepted");
        } catch (bytes memory data) {
            require(keccak256(data) == keccak256(abi.encodeWithSelector(
                InspectionRegistryV2.ZeroAddress.selector)), "wrong constructor error");
        }
    }

    function testConstructorRejectsZeroRegulator() public {
        try new InspectionRegistryV2(address(this), address(0)) {
            revert("zero regulator accepted");
        } catch (bytes memory data) {
            require(keccak256(data) == keccak256(abi.encodeWithSelector(
                InspectionRegistryV2.ZeroAddress.selector)), "wrong constructor error");
        }
    }

    // Satu test function mengeksekusi 12 skenario yang masing-masing memakai fixture baru.
    function testAllTwelveStateOperationPairs() public {
        for (uint8 state = 0; state < 4; state++) {
            for (uint8 op = 0; op < 3; op++) {
                _fresh();
                if (state >= 1) _submit(ID, EVIDENCE);
                if (state >= 2) _approve(ID);
                if (state == 3) {
                    vm.prank(REGULATOR); registry.revoke(ID, REASON);
                }
                bytes32 beforeState = _snapshot(ID);
                bytes memory payload;
                if (op == 0) payload = abi.encodeCall(registry.submit, (ID, EVIDENCE));
                else if (op == 1) payload = abi.encodeCall(registry.approve, (ID));
                else payload = abi.encodeCall(registry.revoke, (ID, REASON));
                vm.prank(op == 0 ? VENDOR : REGULATOR);
                (bool ok, bytes memory data) = address(registry).call(payload);
                if (state == op) {
                    require(ok, "legal transition rejected");
                    (,, InspectionRegistryV2.Status next,) = registry.records(ID);
                    require(uint8(next) == state + 1, "wrong next state");
                } else {
                    _error(ok, data, abi.encodeWithSelector(
                        InspectionRegistryV2.InvalidStatus.selector,
                        ID, InspectionRegistryV2.Status(op), InspectionRegistryV2.Status(state)
                    ));
                    require(_snapshot(ID) == beforeState, "failed call changed record");
                }
            }
        }
    }

    function testRevokeAuditEventAndReason() public {
        _submit(ID, EVIDENCE); _approve(ID);
        vm.recordLogs();
        vm.prank(REGULATOR); registry.revoke(ID, REASON);
        VmWeek10.Log[] memory logs = vm.getRecordedLogs();
        require(logs.length == 2, "expected two revoke logs");
        require(logs[0].emitter == address(registry), "wrong status emitter");
        require(logs[0].topics[0] == keccak256("StatusChanged(bytes32,uint8,uint8,address)"), "wrong status event");
        (uint8 from, uint8 to) = abi.decode(logs[0].data, (uint8, uint8));
        require(from == 2 && to == 3, "wrong transition");
        require(logs[1].emitter == address(registry), "wrong reason emitter");
        require(logs[1].topics.length == 3, "wrong topic count");
        require(logs[1].topics[0] == keccak256("InspectionRevoked(bytes32,bytes32,address)"), "wrong reason event");
        require(logs[1].topics[1] == ID, "wrong id");
        require(logs[1].topics[2] == bytes32(uint256(uint160(REGULATOR))), "wrong actor");
        require(abi.decode(logs[1].data, (bytes32)) == REASON, "wrong logged reason");
        require(registry.revocationReasons(ID) == REASON, "wrong stored reason");
    }

    function testSameTimestampDoesNotImplyWrongOrder() public {
        _submit(ID, EVIDENCE); _approve(ID);
        vm.prank(REGULATOR); registry.revoke(ID, REASON);
        (,, InspectionRegistryV2.Status status, uint64 time) = registry.records(ID);
        require(status == InspectionRegistryV2.Status.REVOKED, "wrong status");
        require(time == 1000, "timestamp should remain equal");
    }

    function testUnauthorizedBeforeStateValidation() public {
        vm.prank(VENDOR);
        (bool ok, bytes memory data) = address(registry).call(abi.encodeCall(registry.approve, (ID)));
        _error(ok, data, abi.encodeWithSignature(
            "AccessControlUnauthorizedAccount(address,bytes32)", VENDOR, RR
        ));
    }

    function testFuzzTwoRecordsRemainIndependent(bytes32 first, bytes32 second) public {
        // Normalisasi mengecualikan zero ID dan membuat dua ID berbeda.
        if (first == bytes32(0)) first = bytes32(uint256(1));
        if (second == bytes32(0) || second == first) {
            second = first == bytes32(uint256(1)) ? bytes32(uint256(2)) : bytes32(uint256(1));
        }
        _submit(first, EVIDENCE); _submit(second, keccak256("report-second"));
        bytes32 secondBefore = _snapshot(second);
        _approve(first);
        require(_snapshot(second) == secondBefore, "cross-record contamination");
        (,, InspectionRegistryV2.Status firstStatus,) = registry.records(first);
        require(firstStatus == InspectionRegistryV2.Status.APPROVED, "first not approved");
    }

    function testFuzzDuplicateCannotChangeEvidence(bytes32 replacement) public {
        _submit(ID, EVIDENCE);
        bytes32 beforeState = _snapshot(ID);
        vm.warp(2000);
        vm.prank(VENDOR);
        (bool ok, bytes memory data) = address(registry).call(
            abi.encodeCall(registry.submit, (ID, replacement))
        );
        _error(ok, data, abi.encodeWithSelector(
            InspectionRegistryV2.InvalidStatus.selector, ID,
            InspectionRegistryV2.Status.NONE, InspectionRegistryV2.Status.SUBMITTED
        ));
        require(_snapshot(ID) == beforeState, "duplicate changed record");
    }
}
