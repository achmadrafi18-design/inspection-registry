// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {InspectionRegistry} from "./InspectionRegistry.sol";

// Interface cheatcode kecil untuk test V1 (minggu ke-9).
interface VmWeek9 {
    function prank(address sender) external;
}

contract InspectionRegistryTest {
    VmWeek9 constant vm = VmWeek9(address(uint160(uint256(keccak256("hevm cheat code")))));

    InspectionRegistry registry;
    address constant VENDOR = address(0xBEEF);
    address constant REGULATOR = address(0xCAFE);
    bytes32 constant ID = keccak256("LIFT-01");
    bytes32 constant EVIDENCE = keccak256("report-v1");

    function setUp() public {
        registry = new InspectionRegistry(REGULATOR);
    }

    function testSubmitStoresRecord() public {
        vm.prank(VENDOR);
        registry.submit(ID, EVIDENCE);
        (address vendor, bytes32 evidence, InspectionRegistry.Status status,) = registry.records(ID);
        require(vendor == VENDOR, "wrong vendor");
        require(evidence == EVIDENCE, "wrong evidence");
        require(status == InspectionRegistry.Status.SUBMITTED, "wrong status");
    }

    function testRegulatorCanApprove() public {
        vm.prank(VENDOR);
        registry.submit(ID, EVIDENCE);
        vm.prank(REGULATOR);
        registry.approve(ID);
        (,, InspectionRegistry.Status status,) = registry.records(ID);
        require(status == InspectionRegistry.Status.APPROVED, "not approved");
    }

    function testNonRegulatorCannotApprove() public {
        vm.prank(VENDOR);
        registry.submit(ID, EVIDENCE);
        vm.prank(VENDOR);
        (bool ok,) = address(registry).call(abi.encodeCall(registry.approve, (ID)));
        require(!ok, "vendor approved");
    }

    function testDuplicateSubmitReverts() public {
        vm.prank(VENDOR);
        registry.submit(ID, EVIDENCE);
        vm.prank(VENDOR);
        (bool ok,) = address(registry).call(
            abi.encodeCall(registry.submit, (ID, keccak256("replacement")))
        );
        require(!ok, "duplicate accepted");
    }
}
