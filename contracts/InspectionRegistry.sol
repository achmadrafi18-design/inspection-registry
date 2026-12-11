// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title InspectionRegistry (V1, minggu ke-9)
/// @notice Versi pertama: satu regulator immutable, semua address boleh submit.
/// @dev Dipertahankan sebagai baseline pembanding untuk V2 (minggu ke-10).
contract InspectionRegistry {
    enum Status { NONE, SUBMITTED, APPROVED, REVOKED }

    struct Record {
        address vendor;
        bytes32 evidenceHash;
        Status status;
        uint64 updatedAt;
    }

    address public immutable regulator;
    mapping(bytes32 => Record) public records;

    error Unauthorized();
    error InvalidStatus();

    event InspectionSubmitted(bytes32 indexed id, address indexed vendor, bytes32 evidenceHash);
    event StatusChanged(bytes32 indexed id, Status status);

    constructor(address regulator_) {
        regulator = regulator_;
    }

    modifier onlyRegulator() {
        if (msg.sender != regulator) revert Unauthorized();
        _;
    }

    function submit(bytes32 id, bytes32 evidenceHash) external {
        if (records[id].status != Status.NONE) revert InvalidStatus();
        records[id] = Record({
            vendor: msg.sender,
            evidenceHash: evidenceHash,
            status: Status.SUBMITTED,
            updatedAt: uint64(block.timestamp)
        });
        emit InspectionSubmitted(id, msg.sender, evidenceHash);
        emit StatusChanged(id, Status.SUBMITTED);
    }

    function approve(bytes32 id) external onlyRegulator {
        Record storage record = records[id];
        if (record.status != Status.SUBMITTED) revert InvalidStatus();
        record.status = Status.APPROVED;
        record.updatedAt = uint64(block.timestamp);
        emit StatusChanged(id, Status.APPROVED);
    }

    function revoke(bytes32 id) external onlyRegulator {
        Record storage record = records[id];
        if (record.status != Status.APPROVED) revert InvalidStatus();
        record.status = Status.REVOKED;
        record.updatedAt = uint64(block.timestamp);
        emit StatusChanged(id, Status.REVOKED);
    }
}
