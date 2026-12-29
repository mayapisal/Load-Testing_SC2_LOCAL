// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import "./StringUtils.sol";
import "./S_ResourceUtils.sol";
import "./CommonTypes.sol";

// ============================================================
// STRUCT FOR DEMAND MATRIX (stack‑safe)
// ============================================================
struct DemandMatrix {
    uint256[] DNos;
    string[] DIDs;
    string[] resourceTypeList;
    uint256[][] quantities;
    uint8[][] criticalities;
    string[][] statuses;
    uint256[][] updatedAtMatrix;
    uint256[][] createdAtMatrix;
}

contract DemandProvider5 {
    using StringUtils for *;
    using S_ResourceUtils for *;

    // ============================================================
    // CONSTANTS
    // ============================================================
    uint256 private constant RESOURCE_COUNT = 4;

    // ============================================================
    // STATE VARIABLES
    // ============================================================
    address public owner;
    address public resourceMappingOwner;

    enum ResourceType { Water, Food, Medical, Cloths }
    enum DemandStatus { NF, PF, F }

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
        uint8 criticality;          // 1..4
        DemandStatus status;
        uint256 createdAt;
        uint256 updatedAt;
    }

    // ============================================================
    // MAPPINGS & ARRAYS
    // ============================================================
    mapping(string => DemandProviderInfo) private providers;
    mapping(address => string) private walletToDID;
    mapping(address => bool) private walletRegistered;
    string[] private providerDIDs;

    // Core demand storage
    DemandRequest[] private demands;

    // Mapping DNo => indices in `demands` for that DNo (optimisation)
    mapping(uint256 => uint256[]) private demandIndicesByDNo;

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
    // CREATE DEMAND (optimised with mapping update)
    // ============================================================
    function createDemandRequest(
        string calldata _DID,
        ResourceType[] calldata _resources,
        uint256[] calldata _quantities,
        uint8[] calldata _criticalities
    ) external onlyRegisteredProvider(_DID) {
        require(_resources.length > 0, "No resources provided");
        require(
            _resources.length == _quantities.length &&
            _resources.length == _criticalities.length,
            "Array mismatch"
        );

        for (uint256 i = 0; i < _criticalities.length; i++) {
            require(_criticalities[i] >= 1 && _criticalities[i] <= 4, "Criticality 1..4");
        }

        uint256 currentDNo = nextDNo++;
        uint256 timestamp = block.timestamp;

        // Reserve space for indices (optional, but helps gas)
        uint256[] storage indices = demandIndicesByDNo[currentDNo];
        uint256 startIdx = demands.length;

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
            // Store index of this demand for fast lookup
            indices.push(startIdx + i);
            emit DemandCreated(currentDNo, _DID, _resources[i], _quantities[i], _criticalities[i]);
        }
    }

    // ============================================================
    // VIEW DEMAND MATRIX (optimised – uses mapping)
    // ============================================================
    function viewDemandMatrix() external view onlyOwner returns (DemandMatrix memory matrix) {
        matrix.resourceTypeList = new string[](RESOURCE_COUNT);
        matrix.resourceTypeList[0] = "Water";
        matrix.resourceTypeList[1] = "Food";
        matrix.resourceTypeList[2] = "Medical";
        matrix.resourceTypeList[3] = "Cloths";

        // First pass: collect eligible DNo
        uint256 maxDNo = nextDNo;
        uint256[] memory eligibleDNoList = new uint256[](maxDNo);
        uint256 count = 0;

        for (uint256 d = 1; d < maxDNo; d++) {
            uint256[] storage indices = demandIndicesByDNo[d];
            bool hasEligible = false;
            for (uint256 j = 0; j < indices.length; j++) {
                DemandRequest storage req = demands[indices[j]];
                if (req.status == DemandStatus.NF || req.status == DemandStatus.PF) {
                    hasEligible = true;
                    break;
                }
            }
            if (hasEligible) {
                eligibleDNoList[count++] = d;
            }
        }

        // Allocate output arrays
        matrix.DNos = new uint256[](count);
        matrix.DIDs = new string[](count);
        matrix.quantities = new uint256[][](count);
        matrix.criticalities = new uint8[][](count);
        matrix.statuses = new string[][](count);
        matrix.updatedAtMatrix = new uint256[][](count);
        matrix.createdAtMatrix = new uint256[][](count);

        // Second pass: fill data
        for (uint256 idx = 0; idx < count; idx++) {
            uint256 dNo = eligibleDNoList[idx];
            matrix.DNos[idx] = dNo;

            matrix.quantities[idx] = new uint256[](RESOURCE_COUNT);
            matrix.criticalities[idx] = new uint8[](RESOURCE_COUNT);
            matrix.statuses[idx] = new string[](RESOURCE_COUNT);
            matrix.updatedAtMatrix[idx] = new uint256[](RESOURCE_COUNT);
            matrix.createdAtMatrix[idx] = new uint256[](RESOURCE_COUNT);

            // Defaults
            for (uint256 r = 0; r < RESOURCE_COUNT; r++) {
                matrix.quantities[idx][r] = 0;
                matrix.criticalities[idx][r] = 0;
                matrix.statuses[idx][r] = "-";
                matrix.updatedAtMatrix[idx][r] = 0;
                matrix.createdAtMatrix[idx][r] = 0;
            }

            bool didSetDID = false;
            uint256[] storage indices = demandIndicesByDNo[dNo];
            for (uint256 j = 0; j < indices.length; j++) {
                DemandRequest storage req = demands[indices[j]];
                uint256 rIndex = uint256(req.resourceType);
                matrix.quantities[idx][rIndex] = req.quantity;
                matrix.criticalities[idx][rIndex] = req.criticality;
                matrix.statuses[idx][rIndex] = statusToString(req.status);
                matrix.updatedAtMatrix[idx][rIndex] = req.updatedAt;
                matrix.createdAtMatrix[idx][rIndex] = req.createdAt;

                if (!didSetDID) {
                    matrix.DIDs[idx] = req.DID;
                    didSetDID = true;
                }
            }
        }
    }

    // ============================================================
    // UPDATE DEMAND (unchanged, but uses helper conversion)
    // ============================================================
    function updateDemand(
    uint256 DNo,
    string memory resourceType,
    uint256 newQty,
    string memory newStatus,
    uint256 updatedAt
) external onlyRegisteredWallet {
    // Convert resource type
    ResourceType localRType = _toLocalResourceType(
        CommonTypes.ResourceType(uint256(S_ResourceUtils.stringToResourceType(resourceType)))
    );

    // Convert status string to enum
    DemandStatus dStatus;
    bytes32 hash = keccak256(bytes(newStatus));
    if (hash == keccak256("NF")) dStatus = DemandStatus.NF;
    else if (hash == keccak256("PF")) dStatus = DemandStatus.PF;
    else if (hash == keccak256("F")) dStatus = DemandStatus.F;
    else revert("Invalid demand status");

    bool found = false;
    uint256[] storage indices = demandIndicesByDNo[DNo];
    for (uint256 i = 0; i < indices.length; i++) {
        DemandRequest storage req = demands[indices[i]];
        if (req.resourceType == localRType) {
            require(providers[req.DID].wallet == msg.sender, "Not authorized");

            // ---- YOUR EXACT LOGIC ----
            req.quantity = newQty;

            if (newQty == 0) {
                req.status = DemandStatus.F;
                req.updatedAt = block.timestamp;
            } else if (newQty > 0) {
                req.status = DemandStatus.PF;
                req.updatedAt = block.timestamp;
            } else {
                // Fallback (unreachable for uint, but kept)
                req.status = dStatus;
                req.updatedAt = updatedAt;
            }
            // ---------------------------

            emit DemandUpdated(DNo, newQty, req.criticality);
            found = true;
            break;
        }
    }
    require(found, "Demand not found");
}
    // ============================================================
    // UPDATE CRITICALITY (optimised with mapping)
    // ============================================================
    function updateDemandCriticality(uint256 DNo, string memory resourceType, uint8 newCriticality) external onlyRegisteredWallet {
        require(newCriticality >= 1 && newCriticality <= 4, "Criticality 1..4");
        ResourceType localRType = _toLocalResourceType(
            CommonTypes.ResourceType(uint256(S_ResourceUtils.stringToResourceType(resourceType)))
        );

        bool found = false;
        uint256[] storage indices = demandIndicesByDNo[DNo];
        for (uint256 i = 0; i < indices.length; i++) {
            DemandRequest storage req = demands[indices[i]];
            if (req.resourceType == localRType) {
                require(providers[req.DID].wallet == msg.sender, "Not authorized");
                req.criticality = newCriticality;
                req.updatedAt = block.timestamp;
                emit DemandUpdated(DNo, req.quantity, newCriticality);
                found = true;
                break;
            }
        }
        require(found, "Demand not found");
    }

    // ============================================================
    // VIEW FUNCTIONS (unchanged, but use mapping for efficiency)
    // ============================================================
    // ... (viewTotalDemandNos, viewDemandsByDNo, viewMyProvider, etc.)
    // Keep them as before – they already use the mapping where appropriate.

    // ============================================================
    // HELPER: Convert CommonTypes.ResourceType to local enum
    // ============================================================
    function _toLocalResourceType(CommonTypes.ResourceType _type) private pure returns (ResourceType) {
        uint256 t = uint256(_type);
        require(t < 4, "Invalid resource type");
        return ResourceType(t);
    }

    // ============================================================
    // STRING HELPERS (unchanged)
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

    // ============================================================
    // OTHER EXISTING FUNCTIONS (unchanged, but list for completeness)
    // ============================================================
    // viewTotalDemandNos, viewDemandsByDNo, viewMyProvider,
    // isRegisteredProvider, getDIDByWallet, isDIDRegistered,
    // getProvider, totalProviders, getProviderDIDByIndex,
    // getProviderWallet, criticalityToString, viewMyDemandCount
    // ... (copy these exactly as they were, they are fine)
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
}