// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {InspectionRegistryV2} from "./InspectionRegistryV2.sol";
import {VmWeek10} from "./InspectionRegistryV2.t.sol";

// Seluruh consumer dan mock dalam file ini hanya untuk pembelajaran/test.
interface IInspectionReadWeek11 {
    function records(bytes32 id) external view returns (
        address vendor, bytes32 evidenceHash, InspectionRegistryV2.Status status, uint64 updatedAt
    );
}

contract InspectionGateWeek11 {
    IInspectionReadWeek11 public immutable source;
    error NotApproved(bytes32 id, InspectionRegistryV2.Status actual);

    constructor(IInspectionReadWeek11 source_) { source = source_; }

    function requireApproved(bytes32 id) external view returns (bool) {
        (,, InspectionRegistryV2.Status status,) = source.records(id);
        if (status != InspectionRegistryV2.Status.APPROVED) revert NotApproved(id, status);
        return true;
    }
}

contract RegistryReadMockWeek11 is IInspectionReadWeek11 {
    InspectionRegistryV2.Status immutable fakeStatus;
    bool immutable broken;
    error DependencyUnavailable();

    constructor(InspectionRegistryV2.Status s, bool shouldRevert) {
        fakeStatus = s; broken = shouldRevert;
    }

    function records(bytes32) external view returns (
        address, bytes32, InspectionRegistryV2.Status, uint64
    ) {
        if (broken) revert DependencyUnavailable();
        return (address(0xBEEF), keccak256("mock-evidence"), fakeStatus, 1000);
    }
}

contract InspectionRegistryMockWeek11Test {
    VmWeek10 constant vm = VmWeek10(address(uint160(uint256(keccak256("hevm cheat code")))));
    bytes32 constant ID = keccak256("LIFT-01");

    function testMockApprovedAccepted() public {
        RegistryReadMockWeek11 mock = new RegistryReadMockWeek11(InspectionRegistryV2.Status.APPROVED, false);
        InspectionGateWeek11 gate = new InspectionGateWeek11(mock);
        require(gate.requireApproved(ID), "approved rejected");
    }

    function testMockRevokedRejected() public {
        RegistryReadMockWeek11 mock = new RegistryReadMockWeek11(InspectionRegistryV2.Status.REVOKED, false);
        InspectionGateWeek11 gate = new InspectionGateWeek11(mock);
        (bool ok, bytes memory data) = address(gate).staticcall(abi.encodeCall(gate.requireApproved, (ID)));
        require(!ok, "revoked accepted");
        require(keccak256(data) == keccak256(abi.encodeWithSelector(
            InspectionGateWeek11.NotApproved.selector, ID, InspectionRegistryV2.Status.REVOKED
        )), "wrong consumer error");
    }

    function testMockDependencyFailurePropagates() public {
        RegistryReadMockWeek11 mock = new RegistryReadMockWeek11(InspectionRegistryV2.Status.APPROVED, true);
        InspectionGateWeek11 gate = new InspectionGateWeek11(mock);
        (bool ok, bytes memory data) = address(gate).staticcall(abi.encodeCall(gate.requireApproved, (ID)));
        require(!ok, "dependency failure ignored");
        require(keccak256(data) == keccak256(abi.encodeWithSelector(
            RegistryReadMockWeek11.DependencyUnavailable.selector
        )), "wrong dependency error");
    }

    function testGateAgainstRealRegistry() public {
        InspectionRegistryV2 real = new InspectionRegistryV2(address(this), address(this));
        real.grantRole(real.VENDOR_ROLE(), address(this));
        real.submit(ID, keccak256("real-evidence"));
        real.approve(ID);
        InspectionGateWeek11 gate = new InspectionGateWeek11(IInspectionReadWeek11(address(real)));
        require(gate.requireApproved(ID), "real approved rejected");
        real.revoke(ID, keccak256("real-reason"));
        (bool ok, bytes memory data) = address(gate).staticcall(abi.encodeCall(gate.requireApproved, (ID)));
        require(!ok, "real revoked accepted");
        require(keccak256(data) == keccak256(abi.encodeWithSelector(
            InspectionGateWeek11.NotApproved.selector, ID, InspectionRegistryV2.Status.REVOKED
        )), "wrong real integration error");
    }
}
