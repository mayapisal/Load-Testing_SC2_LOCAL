// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import "./StringUtils.sol";
import "./S_ResourceUtils.sol";
import "./CommonTypes.sol";

// ============================================================
// STRUCT FOR DEMAND MATRIX (to avoid stack too deep)
// ============================================================
struct DemandMatrix {
    uint256[] DNos;
    string[] DIDs;
    string[] resourceTypeList;
    uint256[][] quantities;
    uint8[][] criticalities;      // <-- added
    string[][] statuses;
    uint256[][] updatedAtMatrix;
    uint256[][] createdAtMatrix;
}

contract DemandProvider2 {

    using StringUtils for *;
    using S_ResourceUtils for *;

    // ============================================================
    // STATE VARIABLES
    // ============================================================

    address public owner;
    address public resourceMappingOwner;

    enum ResourceType {
        Water,
        Food,
        Medical,
        Cloths
    }

    enum DemandStatus {
        NF,
        PF,
        F
    }

    // ============================================================
    // STRUCTS
    // ============================================================

    struct DemandProviderInfo {
        string DID;
        string name;
        address wallet;
        bool exists;
    }

    struct DemandRequest {
        uint256 DNo;
        string DID;
        ResourceType resourceType;
        uint256 quantity;
        uint8 criticality;           // 1..4
        DemandStatus status;
        uint256 createdAt;
        uint256 updatedAt;
    }

    // ============================================================
    // MAPPINGS / ARRAYS
    // ============================================================

    mapping(string => DemandProviderInfo) private providers;
    mapping(address => string) private walletToDID;
    mapping(address => bool) private walletRegistered;
    string[] private providerDIDs;
    DemandRequest[] private demands;
    uint256 private nextDNo = 1;

    // ============================================================
    // EVENTS
    // ============================================================

    event ProviderRegistered(string DID, string name, address indexed wallet);
    event DemandCreated(uint256 DNo, string DID, ResourceType resourceType, uint256 quantity, uint8 criticality);
    event DemandUpdated(uint256 DNo, uint256 quantity, uint8 criticality);

    // ============================================================
    // MODIFIERS
    // ============================================================

    modifier onlyRegisteredProvider(string memory _DID) {
        require(providers[_DID].exists, "DID not registered");
        require(providers[_DID].wallet == msg.sender, "Only registered provider wallet");
        _;
    }

    modifier onlyRegisteredWallet() {
        require(walletRegistered[msg.sender], "Wallet is not a registered demand provider");
        _;
    }

    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner-DemandProvider");
        _;
    }

    // ============================================================
    // CONSTRUCTOR
    // ============================================================

    constructor() {
        owner = msg.sender;
    }

    // ============================================================
    // ADMIN
    // ============================================================

    function setResourceMappingOwner(address _addr) external onlyOwner {
        require(_addr != address(0), "Invalid address");
        resourceMappingOwner = _addr;
    }

    // ============================================================
    // PROVIDER REGISTRATION
    // ============================================================

    function registerProvider(string calldata _DID, string calldata _name) external {
        require(bytes(_DID).length > 0, "DID required");
        require(bytes(_name).length > 0, "Name required");
        require(!providers[_DID].exists, "DID already registered");
        require(!walletRegistered[msg.sender], "Wallet already registered");
        require(msg.sender != address(0), "Invalid wallet");

        providers[_DID] = DemandProviderInfo({
            DID: _DID,
            name: _name,
            wallet: msg.sender,
            exists: true
        });
        providerDIDs.push(_DID);
        walletToDID[msg.sender] = _DID;
        walletRegistered[msg.sender] = true;

        emit ProviderRegistered(_DID, _name, msg.sender);
    }

    // ============================================================
    // CREATE DEMAND
    // ============================================================

    function createDemandRequest(
        string calldata _DID,
        ResourceType[] calldata _resources,
        uint256[] calldata _quantities,
        uint8[] calldata _criticalities
    ) external onlyRegisteredProvider(_DID) {
        require(_resources.length > 0, "No resources provided");
        require(_resources.length == _quantities.length && _resources.length == _criticalities.length, "Array mismatch");

        for (uint256 i = 0; i < _criticalities.length; i++) {
            require(_criticalities[i] >= 1 && _criticalities[i] <= 4, "Criticality must be 1,2,3 or 4");
        }

        uint256 currentDNo = nextDNo++;
        uint256 timestamp = block.timestamp;

        for (uint256 i = 0; i < _resources.length; i++) {
            demands.push(DemandRequest({
                DNo: currentDNo,
                DID: _DID,
                resourceType: _resources[i],
                quantity: _quantities[i],
                criticality: _criticalities[i],
                status: DemandStatus.NF,
                createdAt: timestamp,
                updatedAt: timestamp
            }));
            emit DemandCreated(currentDNo, _DID, _resources[i], _quantities[i], _criticalities[i]);
        }
    }

    // ============================================================
    // VIEW DEMAND MATRIX (returns struct – stack‑safe)
    // ============================================================

    function viewDemandMatrix() external view onlyOwner returns (DemandMatrix memory matrix) {
        uint256 resourceCount = 4;

        matrix.resourceTypeList = new string[](resourceCount);
        matrix.resourceTypeList[0] = "Water";
        matrix.resourceTypeList[1] = "Food";
        matrix.resourceTypeList[2] = "Medical";
        matrix.resourceTypeList[3] = "Cloths";

        uint256 maxDNo = nextDNo;

        // First pass – count eligible DNo
        uint256 count = 0;
        for (uint256 d = 1; d < maxDNo; ) {
            bool found = false;
            for (uint256 i = 0; i < demands.length; ) {
                if (demands[i].DNo == d &&
                    (demands[i].status == DemandStatus.NF || demands[i].status == DemandStatus.PF)) {
                    found = true;
                    break;
                }
                unchecked { ++i; }
            }
            if (found) {
                unchecked { ++count; }
            }
            unchecked { ++d; }
        }

        // Allocate arrays
        matrix.DNos = new uint256[](count);
        matrix.DIDs = new string[](count);
        matrix.quantities = new uint256[][](count);
        matrix.criticalities = new uint8[][](count);
        matrix.statuses = new string[][](count);
        matrix.updatedAtMatrix = new uint256[][](count);
        matrix.createdAtMatrix = new uint256[][](count);

        // Second pass – fill data
        uint256 idx = 0;
        for (uint256 d = 1; d < maxDNo; ) {
            bool hasEligible = false;
            for (uint256 i = 0; i < demands.length; ) {
                if (demands[i].DNo == d &&
                    (demands[i].status == DemandStatus.NF || demands[i].status == DemandStatus.PF)) {
                    hasEligible = true;
                    break;
                }
                unchecked { ++i; }
            }

            if (hasEligible) {
                matrix.DNos[idx] = d;
                matrix.quantities[idx] = new uint256[](resourceCount);
                matrix.criticalities[idx] = new uint8[](resourceCount);
                matrix.statuses[idx] = new string[](resourceCount);
                matrix.updatedAtMatrix[idx] = new uint256[](resourceCount);
                matrix.createdAtMatrix[idx] = new uint256[](resourceCount);

                for (uint256 r = 0; r < resourceCount; ) {
                    matrix.quantities[idx][r] = 0;
                    matrix.criticalities[idx][r] = 0;
                    matrix.statuses[idx][r] = "-";
                    matrix.updatedAtMatrix[idx][r] = 0;
                    matrix.createdAtMatrix[idx][r] = 0;
                    unchecked { ++r; }
                }

                bool didSetDID = false;
                for (uint256 i = 0; i < demands.length; ) {
                    if (demands[i].DNo == d) {
                        uint256 rIndex = uint256(demands[i].resourceType);
                        matrix.quantities[idx][rIndex] = demands[i].quantity;
                        matrix.criticalities[idx][rIndex] = demands[i].criticality;  // CRITICALITY ADDED
                        matrix.statuses[idx][rIndex] = statusToString(demands[i].status);
                        matrix.updatedAtMatrix[idx][rIndex] = demands[i].updatedAt;
                        matrix.createdAtMatrix[idx][rIndex] = demands[i].createdAt;

                        if (!didSetDID) {
                            matrix.DIDs[idx] = demands[i].DID;
                            didSetDID = true;
                        }
                    }
                    unchecked { ++i; }
                }
                unchecked { ++idx; }
            }
            unchecked { ++d; }
        }
        require(idx == count, "Internal counting mismatch");
    }

    // ============================================================
    // UPDATE DEMAND (called by Allocation contract)
    // ============================================================

    function updateDemand(
        uint256 DNo,
        string memory resourceType,
        uint256 newQty,
        string memory newStatus,
        uint256 updatedAt
    ) external onlyRegisteredWallet {
        CommonTypes.ResourceType rType = CommonTypes.ResourceType(
            uint256(S_ResourceUtils.stringToResourceType(resourceType))
        );
        ResourceType localRType;
        if (rType == CommonTypes.ResourceType.Water) localRType = ResourceType.Water;
        else if (rType == CommonTypes.ResourceType.Food) localRType = ResourceType.Food;
        else if (rType == CommonTypes.ResourceType.Medical) localRType = ResourceType.Medical;
        else if (rType == CommonTypes.ResourceType.Cloths) localRType = ResourceType.Cloths;
        else revert("Invalid resource type");

        DemandStatus dStatus;
        if (keccak256(bytes(newStatus)) == keccak256(bytes("NF"))) dStatus = DemandStatus.NF;
        else if (keccak256(bytes(newStatus)) == keccak256(bytes("PF"))) dStatus = DemandStatus.PF;
        else if (keccak256(bytes(newStatus)) == keccak256(bytes("F"))) dStatus = DemandStatus.F;
        else revert("Invalid demand status");

        bool found = false;
        for (uint256 i = 0; i < demands.length; i++) {
            if (demands[i].DNo == DNo && demands[i].resourceType == localRType) {
                require(providers[demands[i].DID].wallet == msg.sender, "Not authorized for this demand");
                demands[i].quantity = newQty;
                if (newQty == 0) {
                    demands[i].status = DemandStatus.F;
                    demands[i].updatedAt = block.timestamp;
                } else if (newQty > 0) {
                    demands[i].status = DemandStatus.PF;
                    demands[i].updatedAt = block.timestamp;
                } else {
                    demands[i].status = dStatus;
                    demands[i].updatedAt = updatedAt;
                }
                emit DemandUpdated(DNo, newQty, demands[i].criticality);
                found = true;
                break;
            }
        }
        require(found, "Demand not found");
    }

    // ============================================================
    // UPDATE CRITICALITY
    // ============================================================

    function updateDemandCriticality(uint256 DNo, string memory resourceType, uint8 newCriticality) external onlyRegisteredWallet {
        require(newCriticality >= 1 && newCriticality <= 4, "Criticality must be 1,2,3 or 4");
        CommonTypes.ResourceType rType = CommonTypes.ResourceType(
            uint256(S_ResourceUtils.stringToResourceType(resourceType))
        );
        ResourceType localRType;
        if (rType == CommonTypes.ResourceType.Water) localRType = ResourceType.Water;
        else if (rType == CommonTypes.ResourceType.Food) localRType = ResourceType.Food;
        else if (rType == CommonTypes.ResourceType.Medical) localRType = ResourceType.Medical;
        else if (rType == CommonTypes.ResourceType.Cloths) localRType = ResourceType.Cloths;
        else revert("Invalid resource type");

        bool found = false;
        for (uint256 i = 0; i < demands.length; i++) {
            if (demands[i].DNo == DNo && demands[i].resourceType == localRType) {
                require(providers[demands[i].DID].wallet == msg.sender, "Not authorized");
                demands[i].criticality = newCriticality;
                demands[i].updatedAt = block.timestamp;
                emit DemandUpdated(DNo, demands[i].quantity, newCriticality);
                found = true;
                break;
            }
        }
        require(found, "Demand not found");
    }

    // ============================================================
    // VIEW TOTAL DEMAND NOS
    // ============================================================

    function viewTotalDemandNos() external view returns (uint256) {
        if (msg.sender == owner) {
            return demands.length;
        }
        string memory userDID = walletToDID[msg.sender];
        require(bytes(userDID).length > 0, "Caller is not a registered user");
        uint256 total = 0;
        for (uint256 i = 0; i < demands.length; i++) {
            if (keccak256(bytes(demands[i].DID)) == keccak256(bytes(userDID))) {
                total++;
            }
        }
        return total;
    }

    // ============================================================
    // VIEW DEMANDS BY DNO
    // ============================================================

    function viewDemandsByDNo(uint256 _DNo)
        external
        view
        returns (
            string memory DID,
            string[] memory resourceTypes,
            uint256[] memory quantities,
            uint8[] memory criticalities,
            string[] memory statuses,
            uint256[] memory createdAts,
            uint256[] memory updatedAts
        )
    {
        bool isOwner = msg.sender == owner;   // fixed: owner is variable
        string memory callerDID;
        if (!isOwner) {
            callerDID = walletToDID[msg.sender];
            require(bytes(callerDID).length > 0, "Not a registered Demand Provider");
        }

        uint256 demandsLen = demands.length;
        uint256 count = 0;
        for (uint256 i = 0; i < demandsLen; i++) {
            bool matchesDNo = demands[i].DNo == _DNo;
            if (matchesDNo) {
                if (isOwner) {
                    count++;
                } else if (keccak256(bytes(demands[i].DID)) == keccak256(bytes(callerDID))) {
                    count++;
                }
            }
        }
        require(count > 0, "No demand found or unauthorized");

        resourceTypes = new string[](count);
        quantities = new uint256[](count);
        criticalities = new uint8[](count);
        statuses = new string[](count);
        createdAts = new uint256[](count);
        updatedAts = new uint256[](count);

        uint256 idx = 0;
        for (uint256 i = 0; i < demandsLen; i++) {
            if (demands[i].DNo == _DNo) {
                bool authorized = isOwner;
                if (!isOwner) {
                    authorized = keccak256(bytes(demands[i].DID)) == keccak256(bytes(callerDID));
                }
                if (authorized) {
                    if (idx == 0) {
                        DID = demands[i].DID;
                    }
                    resourceTypes[idx] = resourceTypeToString(demands[i].resourceType);
                    quantities[idx] = demands[i].quantity;
                    criticalities[idx] = demands[i].criticality;
                    statuses[idx] = statusToString(demands[i].status);
                    createdAts[idx] = demands[i].createdAt;
                    updatedAts[idx] = demands[i].updatedAt;
                    idx++;
                }
            }
        }
    }

    // ============================================================
    // OTHER VIEW FUNCTIONS
    // ============================================================

    function viewMyProvider() external view onlyOwner returns (string memory DID, string memory name, address wallet) {
        string memory did = walletToDID[msg.sender];
        DemandProviderInfo storage provider = providers[did];
        return (provider.DID, provider.name, provider.wallet);
    }

    function isRegisteredProvider(address _wallet) external view returns (bool) {
        return walletRegistered[_wallet];
    }

    function getDIDByWallet(address _wallet) external view returns (string memory) {
        require(walletRegistered[_wallet], "Wallet not registered");
        return walletToDID[_wallet];
    }

    function isDIDRegistered(string calldata _DID) external view returns (bool) {
        return providers[_DID].exists;
    }

    function getProvider(string calldata _DID) external view returns (string memory DID, string memory name, address wallet, bool exists) {
        require(providers[_DID].exists, "DID not registered");
        DemandProviderInfo storage provider = providers[_DID];
        return (provider.DID, provider.name, provider.wallet, provider.exists);
    }

    function totalProviders() external view returns (uint256) {
        return providerDIDs.length;
    }

    function getProviderDIDByIndex(uint256 index) external view returns (string memory) {
        require(index < providerDIDs.length, "Invalid index");
        return providerDIDs[index];
    }

    function getProviderWallet(string calldata _DID) external view returns (address) {
        require(providers[_DID].exists, "DID not registered");
        return providers[_DID].wallet;
    }

    function criticalityToString(uint8 criticality) public pure returns (string memory) {
        require(criticality >= 1 && criticality <= 4, "Invalid criticality");
        if (criticality == 1) return "Low";
        if (criticality == 2) return "Moderate";
        if (criticality == 3) return "High";
        return "Critical";
    }

    function viewMyDemandCount() external view onlyOwner returns (uint256 count) {
        string memory callerDID = walletToDID[msg.sender];
        for (uint256 i = 0; i < demands.length; i++) {
            if (keccak256(bytes(demands[i].DID)) == keccak256(bytes(callerDID))) {
                count++;
            }
        }
    }

    // ============================================================
    // HELPER FUNCTIONS (added)
    // ============================================================

    function resourceTypeToString(ResourceType _type) internal pure returns (string memory) {
        if (_type == ResourceType.Water) return "Water";
        if (_type == ResourceType.Food) return "Food";
        if (_type == ResourceType.Medical) return "Medical";
        if (_type == ResourceType.Cloths) return "Cloths";
        revert("Invalid resource type");
    }

    function statusToString(DemandStatus _status) internal pure returns (string memory) {
        if (_status == DemandStatus.NF) return "NF";
        if (_status == DemandStatus.PF) return "PF";
        if (_status == DemandStatus.F) return "F";
        revert("Invalid demand status");
    }
}