// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./DemandProvider1.sol";
import "./ResourceProvider.sol";
import "./StringUtils.sol";

contract Mapping12 {
    address public owner;

    DemandProvider1 public demandProvider1;
    ResourceProvider public resourceProvider1;

    uint256 public nextAllocationId;
    uint256 public nextMatrixId;

    struct Allocation {
        uint256 Allocid;
        uint256 demandId;
        string demandStatus;
        uint256 supplierId;
        string supplierFlag;
        string resourceType;
        uint256 allocatedQty;
    }

    struct AllocationMatrix {
        uint256 matrixId;
        uint256 timestamp;
        uint256[] allocationIds;
    }

    Allocation[] public allocations;
    mapping(uint256 => AllocationMatrix) public allocationMatrices;
    uint256[] public allMatrixIds;

    mapping(bytes32 => uint256) public latestAllocationIdByKey;

    struct DemandMatrix {
        uint256[] dnos;
        string[] resourceTypes;
        uint256[][] quantities;
        string[][] statuses;
    }

    struct SupplierMatrix {
        uint256[] ids;
        uint256[][] quantities;
        string[][] flags;
    }

    modifier onlyOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }

    constructor(address _demandProvider, address _resourceProvider) {
        owner = msg.sender;
        demandProvider1 = DemandProvider1(_demandProvider);
        resourceProvider1 = ResourceProvider(_resourceProvider);
        nextAllocationId = 1;
        nextMatrixId = 1;
    }

    // ---------------- DEMAND MATRIX ----------------
    function getDemandMatrix()
        external
        view
        returns (
            uint256[] memory DNos,
            string[] memory DIDs,
            string[] memory ResourceTypes,
            uint256[][] memory Quantities,
            string[][] memory Statuses
        )
    {
        uint256[][] memory ignored; // last return value not needed
        (
            DNos,
            DIDs,
            ResourceTypes,
            Quantities,
            Statuses,
            ignored
        ) = demandProvider1.viewDemandMatrix();
    }

    // ---------------- SUPPLIER MATRIX ----------------
    function getSupplierMatrix()
        external
        view
        returns (
            uint256[] memory ProviderIds,
            string[] memory ProviderNames,
            string[] memory ResourceTypes,
            uint256[][] memory Quantities,
            string[][] memory Flags
        )
    {
        string[][] memory ignored; // last return value not needed
        (
            ProviderIds,
            ProviderNames,
            ResourceTypes,
            Quantities,
            Flags,
            ignored
        ) = resourceProvider1.viewSupplierMatrix();
    }

    // ---------------- RUN ALLOCATION ----------------
    function runAllocation(uint256 maxDemands) external onlyOwner {
        require(maxDemands > 0, "maxDemands must be > 0");

        uint256 matrixId = nextMatrixId++;
        uint256 timestamp = block.timestamp;

        AllocationMatrix storage matrix = allocationMatrices[matrixId];
        matrix.matrixId = matrixId;
        matrix.timestamp = timestamp;

        // Load demand matrix
        DemandMatrix memory demand;
        uint256[][] memory ignoredDemand;
        (
            demand.dnos,
            ,
            demand.resourceTypes,
            demand.quantities,
            demand.statuses,
            ignoredDemand
        ) = demandProvider1.viewDemandMatrix();

        uint256 totalDemands = demand.dnos.length;
        if (totalDemands > maxDemands) {
            totalDemands = maxDemands;
        }

        // Load supplier matrix
        SupplierMatrix memory supply;
        string[][] memory ignoredSupply;
        (
            supply.ids,
            ,
            ,
            supply.quantities,
            supply.flags,
            ignoredSupply
        ) = resourceProvider1.viewSupplierMatrix();

        // Loop through demands
        for (uint256 d = 0; d < totalDemands; d++) {
            for (uint256 r = 0; r < demand.resourceTypes.length; r++) {
                uint256 demandQty = demand.quantities[d][r];

                if (
                    demandQty > 0 &&
                    (
                        keccak256(bytes(demand.statuses[d][r])) ==
                        keccak256(bytes("NF")) ||
                        keccak256(bytes(demand.statuses[d][r])) ==
                        keccak256(bytes("PF"))
                    )
                ) {
                    // Track whether any allocation happened for this demand-resource pair
                    bool allocationMadeForPair = false;

                    for (uint256 s = 0; s < supply.ids.length; s++) {
                        uint256 supplyQty = supply.quantities[s][r];
                        string memory flag = supply.flags[s][r];

                        if (
                            supplyQty > 0 &&
                            (
                                keccak256(bytes(flag)) == keccak256(bytes("NA")) ||
                                keccak256(bytes(flag)) == keccak256(bytes("PA"))
                            )
                        ) {
                            uint256 allocateQty = demandQty <= supplyQty
                                ? demandQty
                                : supplyQty;

                            // Defensive check: only create allocation if allocateQty > 0
                            if (allocateQty > 0) {
                                allocations.push(
                                    Allocation({
                                        Allocid: nextAllocationId,
                                        demandId: demand.dnos[d],
                                        demandStatus: demand.statuses[d][r],
                                        supplierId: supply.ids[s],
                                        supplierFlag: supply.flags[s][r],
                                        resourceType: demand.resourceTypes[r],
                                        allocatedQty: allocateQty
                                    })
                                );

                                // push allocation id only when allocation is actually created
                                matrix.allocationIds.push(nextAllocationId);

                                // update latest allocation reference
                                bytes32 key = keccak256(
                                    abi.encodePacked(
                                        demand.dnos[d],
                                        demand.resourceTypes[r]
                                    )
                                );
                                latestAllocationIdByKey[key] = nextAllocationId;

                                nextAllocationId++;

                                allocationMadeForPair = true;

                                // update local copies for further loop logic
                                demandQty -= allocateQty;
                                supplyQty -= allocateQty;

                                supply.quantities[s][r] = supplyQty;
                                demand.quantities[d][r] = demandQty;

                                supply.flags[s][r] = (supplyQty == 0) ? "A" : "PA";
                                demand.statuses[d][r] = (demandQty == 0)
                                    ? "F"
                                    : "PF";

                                // persist changes back to providers
                                demandProvider1.updateDemand(
                                    demand.dnos[d],
                                    demand.resourceTypes[r],
                                    demandQty,
                                    demand.statuses[d][r],
                                    block.timestamp
                                );

                                resourceProvider1.updateSupplier(
                                    supply.ids[s],
                                    demand.resourceTypes[r],
                                    supplyQty,
                                    supply.flags[s][r],
                                    block.timestamp
                                );

                                // if demand satisfied, break out of supplier loop for this resource
                                if (demandQty == 0) break;
                            } // end allocateQty > 0 check
                        } // end supplyQty>0 & flag check
                    } // end supplier loop

                    // If no allocationMadeForPair remains false => no supplier had available qty,
                    // so we do not create any allocation id / entry for that demand/resource.
                    // (We also don't change statuses or push placeholder entries.)
                    // Continue to next resource.
                } // end demandQty > 0 & status check
            } // end resource loop
        } // end demand loop

        allMatrixIds.push(matrixId);
    }

    // ---------------- MATRIX VIEWS ----------------
    function getAllMatrixIds() external view returns (uint256[] memory) {
        return allMatrixIds;
    }

    /// @notice Get full details of a matrix by its ID
    function getMatrixDetails(uint256 matrixId)
        external
        view
        returns (
            uint256 id,
            uint256[] memory allocationIds,
            uint256[] memory allocationDNos,
            string[] memory allocatedTo,
            string[] memory resourceTypes,
            uint256[] memory allocatedQty
        )
    {
        AllocationMatrix storage m = allocationMatrices[matrixId];
        require(m.matrixId > 0, "Matrix not found");

        uint256 count = m.allocationIds.length;

        allocationIds = new uint256[](count);
        allocationDNos = new uint256[](count);
        allocatedTo = new string[](count);
        resourceTypes = new string[](count);
        allocatedQty = new uint256[](count);

        for (uint256 i = 0; i < count; i++) {
            Allocation memory a = allocations[m.allocationIds[i] - 1];

            allocationIds[i] = a.Allocid;
            allocationDNos[i] = a.demandId;
            allocatedTo[i] = string(
                abi.encodePacked("SID ", StringUtils.uintToString(a.supplierId))
            );
            resourceTypes[i] = a.resourceType;
            allocatedQty[i] = a.allocatedQty;
        }

        id = matrixId;
    }

    function getAllocationDetails(
        uint256 allocationId
    )
        external
        view
        returns (
            uint256,
            uint256,
            string memory,
            uint256,
            string memory,
            string memory,
            uint256
        )
    {
        Allocation storage alloc = allocations[allocationId - 1];
        return (
            alloc.Allocid,
            alloc.demandId,
            alloc.demandStatus,
            alloc.supplierId,
            alloc.supplierFlag,
            alloc.resourceType,
            alloc.allocatedQty
        );
    }

    function getLatestAllocationForDemandResource(
        uint256 demandId,
        string memory resourceType
    ) external view returns (uint256) {
        bytes32 key = keccak256(abi.encodePacked(demandId, resourceType));
        return latestAllocationIdByKey[key];
    }
}
