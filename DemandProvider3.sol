// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import "./StringUtils.sol";
import "./S_ResourceUtils.sol";
import "./CommonTypes.sol";

contract DemandProvider3 {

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

        // Wallet which registered this Demand Provider
        address wallet;

        bool exists;
    }

    struct DemandRequest {
        uint256 DNo;
        string DID;
        ResourceType resourceType;
        uint256 quantity;

        // Allowed values:
        // 1 = Low
        // 2 = Moderate
        // 3 = High
        // 4 = Critical
        uint8 criticality;

        DemandStatus status;
        uint256 createdAt;
        uint256 updatedAt;
    }

    // ============================================================
    // MAPPINGS / ARRAYS
    // ============================================================

    // DID => Demand Provider information
    mapping(string => DemandProviderInfo) private providers;

    // Wallet => DID
    // Used to make sure one wallet cannot register multiple providers
    mapping(address => string) private walletToDID;

    // Check whether wallet has already registered
    mapping(address => bool) private walletRegistered;

    // List of all registered DIDs
    string[] private providerDIDs;

    // All demands
    DemandRequest[] private demands;

    // Demand number starts from 1
    uint256 private nextDNo = 1;

    // ============================================================
    // EVENTS
    // ============================================================

    event ProviderRegistered(
        string DID,
        string name,
        address indexed wallet
    );

    event DemandCreated(
        uint256 DNo,
        string DID,
        ResourceType resourceType,
        uint256 quantity,
        uint8 criticality
    );

    event DemandUpdated(
        uint256 DNo,
        uint256 quantity,
        uint8 criticality
    );

    // ============================================================
    // MODIFIERS
    // ============================================================

    /*
     * Only the wallet which registered the specified DID
     * can execute the function.
     */
    modifier onlyRegisteredProvider(string memory _DID) {

        require(
            providers[_DID].exists,
            "DID not registered"
        );

        require(
            providers[_DID].wallet == msg.sender,
            "Only registered provider wallet"
        );

        _;
    }

    /*
     * Checks that the caller is a registered Demand Provider.
     */
    modifier onlyRegisteredWallet() {

        require(
            walletRegistered[msg.sender],
            "Wallet is not a registered demand provider"
        );

        _;
    }

    // ============================================================
    // CONSTRUCTOR
    // ============================================================

    constructor() {
        owner = msg.sender;
    }

    // ============================================================
    // ADMIN / OWNER FUNCTION
    // ============================================================

    /*
     * This function remains owner controlled because it is
     * an administrative contract-to-contract configuration.
     */
    function setResourceMappingOwner(address _addr)
        external
        onlyOwner
    {
        require(
            _addr != address(0),
            "Invalid address"
        );

        resourceMappingOwner = _addr;
    }

    // ============================================================
    // OWNER MODIFIER
    // ============================================================

    modifier onlyOwner() {
        require(
            msg.sender == owner,
            "Only owner-DemandProvider"
        );

        _;
    }

    // ============================================================
    // DEMAND PROVIDER REGISTRATION
    // ============================================================

    /*
     * Anyone can register a Demand Provider.
     *
     * The wallet which calls this function becomes the
     * authorized wallet for the registered DID.
     *
     * Example:
     *
     * Wallet A -> registerProvider("DP001", "ABC Organization")
     *
     * Then only Wallet A can create/update demands for DP001.
     */
    function registerProvider(
        string calldata _DID,
        string calldata _name
    )
        external
    {
        require(
            bytes(_DID).length > 0,
            "DID required"
        );

        require(
            bytes(_name).length > 0,
            "Name required"
        );

        require(
            !providers[_DID].exists,
            "DID already registered"
        );

        require(
            !walletRegistered[msg.sender],
            "Wallet already registered"
        );

        require(
            msg.sender != address(0),
            "Invalid wallet"
        );

        providers[_DID] = DemandProviderInfo({
            DID: _DID,
            name: _name,
            wallet: msg.sender,
            exists: true
        });

        providerDIDs.push(_DID);

        walletToDID[msg.sender] = _DID;
        walletRegistered[msg.sender] = true;

        emit ProviderRegistered(
            _DID,
            _name,
            msg.sender
        );
    }

    // ============================================================
    // CREATE DEMAND
    // ============================================================

    /*
     * Only the wallet registered for _DID can create a demand.
     *
     * Criticality:
     * 1 = Low
     * 2 = Moderate
     * 3 = High
     * 4 = Critical
     */
    function createDemandRequest(
        string calldata _DID,
        ResourceType[] calldata _resources,
        uint256[] calldata _quantities,
        uint8[] calldata _criticalities
    )
        external
        onlyRegisteredProvider(_DID)
    {
        require(
            _resources.length > 0,
            "No resources provided"
        );

        require(
            _resources.length == _quantities.length &&
            _resources.length == _criticalities.length,
            "Array mismatch"
        );

        // --------------------------------------------------------
        // Validate criticality
        // --------------------------------------------------------

        for (
            uint256 i = 0;
            i < _criticalities.length;
            i++
        ) {
            require(
                _criticalities[i] >= 1 &&
                _criticalities[i] <= 4,
                "Criticality must be 1, 2, 3 or 4"
            );
        }

        uint256 currentDNo = nextDNo++;

        uint256 timestamp = block.timestamp;

        // --------------------------------------------------------
        // Store demands
        // --------------------------------------------------------

        for (
            uint256 i = 0;
            i < _resources.length;
            i++
        ) {

            demands.push(
                DemandRequest({
                    DNo: currentDNo,
                    DID: _DID,
                    resourceType: _resources[i],
                    quantity: _quantities[i],
                    criticality: _criticalities[i],
                    status: DemandStatus.NF,
                    createdAt: timestamp,
                    updatedAt: timestamp
                })
            );

            emit DemandCreated(
                currentDNo,
                _DID,
                _resources[i],
                _quantities[i],
                _criticalities[i]
            );
        }
    }

    // ============================================================
    // DEMAND MATRIX
    // ============================================================

    /*
     * Returns only the demands belonging to the caller's DID.
     *
     * Therefore:
     *
     * Registered Wallet A
     *      -> sees only Wallet A / DID A demands
     *
     * Registered Wallet B
     *      -> sees only Wallet B / DID B demands
     */

// ============================================================
// HELPER FUNCTIONS (add these inside the contract)
// ============================================================


// ============================================================
// REFACTORED viewDemandMatrix – stack‑friendly
// ============================================================

function viewDemandMatrix()
    external
    view
    onlyOwner
    returns (
        uint256[] memory DNos,
        string[] memory DIDs,
        string[] memory resourceTypeList,
        uint256[][] memory quantities,
        uint8[][] memory criticalities,   // <-- now included
        string[][] memory statuses,
        uint256[][] memory updatedAtMatrix,
        uint256[][] memory createdAtMatrix
    )
{
    uint256 resourceCount = 4;   // Water, Food, Medical, Cloths

    // Resource type names
    resourceTypeList = new string[](resourceCount);
    resourceTypeList[0] = "Water";
    resourceTypeList[1] = "Food";
    resourceTypeList[2] = "Medical";
    resourceTypeList[3] = "Cloths";

    uint256 maxDNo = nextDNo;   // we know the upper bound

    // ---------------------------------------------------------
    // FIRST PASS: count how many DNo have any NF/PF demand
    // ---------------------------------------------------------
    uint256 count = 0;
    for (uint256 d = 1; d < maxDNo; ) {
        bool found = false;
        for (uint256 i = 0; i < demands.length; ) {
            if (demands[i].DNo == d &&
                (demands[i].status == DemandStatus.NF ||
                 demands[i].status == DemandStatus.PF)) {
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

    // ---------------------------------------------------------
    // SECOND PASS: allocate arrays and fill data
    // ---------------------------------------------------------
    DNos = new uint256[](count);
    DIDs = new string[](count);
    quantities = new uint256[][](count);
    criticalities = new uint8[][](count);
    statuses = new string[][](count);
    updatedAtMatrix = new uint256[][](count);
    createdAtMatrix = new uint256[][](count);

    uint256 idx = 0;
    for (uint256 d = 1; d < maxDNo; ) {
        bool hasEligible = false;
        // check again if this DNo is eligible
        for (uint256 i = 0; i < demands.length; ) {
            if (demands[i].DNo == d &&
                (demands[i].status == DemandStatus.NF ||
                 demands[i].status == DemandStatus.PF)) {
                hasEligible = true;
                break;
            }
            unchecked { ++i; }
        }

        if (hasEligible) {
            DNos[idx] = d;

            // Initialize arrays for this row
            quantities[idx] = new uint256[](resourceCount);
            criticalities[idx] = new uint8[](resourceCount);
            statuses[idx] = new string[](resourceCount);
            updatedAtMatrix[idx] = new uint256[](resourceCount);
            createdAtMatrix[idx] = new uint256[](resourceCount);

            // Default values
            for (uint256 r = 0; r < resourceCount; ) {
                quantities[idx][r] = 0;
                criticalities[idx][r] = 0;
                statuses[idx][r] = "-";
                updatedAtMatrix[idx][r] = 0;
                createdAtMatrix[idx][r] = 0;
                unchecked { ++r; }
            }

            bool didSetDID = false;
            // Fill actual demand data for this DNo
            for (uint256 i = 0; i < demands.length; ) {
                if (demands[i].DNo == d) {
                    uint256 rIndex = uint256(demands[i].resourceType);
                    quantities[idx][rIndex] = demands[i].quantity;
                    criticalities[idx][rIndex] = demands[i].criticality;   // NEW
                    statuses[idx][rIndex] = statusToString(demands[i].status);
                    updatedAtMatrix[idx][rIndex] = demands[i].updatedAt;
                    createdAtMatrix[idx][rIndex] = demands[i].createdAt;

                    if (!didSetDID) {
                        DIDs[idx] = demands[i].DID;
                        didSetDID = true;
                    }
                }
                unchecked { ++i; }
            }

            unchecked { ++idx; }
        }
        unchecked { ++d; }
    }

    // Assert that idx == count (should always be true)
    require(idx == count, "Internal counting mismatch");
}
    // ============================================================
    // UPDATE DEMAND
    // ============================================================

    /*
     * Only the registered wallet belonging to the DID
     * associated with the DNo can update the demand.
     *
     * Criticality is NOT changed by this function.
     *
     * If you want criticality to also be editable during update,
     * use the separate function provided below.
     */
    function updateDemand(
        uint256 DNo,
        string memory resourceType,
        uint256 newQty,
        string memory newStatus,
        uint256 updatedAt
    )
        external
        onlyRegisteredWallet
    {

        CommonTypes.ResourceType rType =
            CommonTypes.ResourceType(
                uint256(
                    S_ResourceUtils.stringToResourceType(
                        resourceType
                    )
                )
            );

        ResourceType localRType;

        if (
            rType ==
            CommonTypes.ResourceType.Water
        ) {
            localRType = ResourceType.Water;
        }
        else if (
            rType ==
            CommonTypes.ResourceType.Food
        ) {
            localRType = ResourceType.Food;
        }
        else if (
            rType ==
            CommonTypes.ResourceType.Medical
        ) {
            localRType = ResourceType.Medical;
        }
        else if (
            rType ==
            CommonTypes.ResourceType.Cloths
        ) {
            localRType = ResourceType.Cloths;
        }
        else {
            revert("Invalid resource type");
        }

        DemandStatus dStatus;

        if (
            keccak256(bytes(newStatus)) ==
            keccak256(bytes("NF"))
        ) {

            dStatus = DemandStatus.NF;

        }
        else if (
            keccak256(bytes(newStatus)) ==
            keccak256(bytes("PF"))
        ) {

            dStatus = DemandStatus.PF;

        }
        else if (
            keccak256(bytes(newStatus)) ==
            keccak256(bytes("F"))
        ) {

            dStatus = DemandStatus.F;

        }
        else {

            revert("Invalid demand status");
        }

        // --------------------------------------------------------
        // Find demand and verify wallet ownership
        // --------------------------------------------------------

        bool found = false;

        for (
            uint256 i = 0;
            i < demands.length;
            i++
        ) {

            if (
                demands[i].DNo == DNo &&
                demands[i].resourceType == localRType
            ) {

                require(
                    providers[demands[i].DID].wallet ==
                    msg.sender,
                    "Not authorized for this demand"
                );

                demands[i].quantity = newQty;

                // If quantity becomes zero,
                // demand is automatically fulfilled.
                if (newQty == 0) {

                    demands[i].status =
                        DemandStatus.F;

                    demands[i].updatedAt =
                        block.timestamp;
                }
                else if (newQty > 0) {

                    demands[i].status =
                        DemandStatus.PF;

                    demands[i].updatedAt =
                        block.timestamp;
                }
                else {

                    demands[i].status =
                        dStatus;

                    demands[i].updatedAt =
                        updatedAt;
                }

                emit DemandUpdated(
                    DNo,
                    newQty,
                    demands[i].criticality
                );

                found = true;

                break;
            }
        }

        require(
            found,
            "Demand not found"
        );
    }

    // ============================================================
    // UPDATE DEMAND CRITICALITY
    // ============================================================

    /*
     * Allows the registered Demand Provider to update
     * criticality of its own demand.
     *
     * Allowed:
     * 1, 2, 3, 4
     */
    function updateDemandCriticality(
        uint256 DNo,
        string memory resourceType,
        uint8 newCriticality
    )
        external
        onlyRegisteredWallet
    {

        require(
            newCriticality >= 1 &&
            newCriticality <= 4,
            "Criticality must be 1, 2, 3 or 4"
        );

        CommonTypes.ResourceType rType =
            CommonTypes.ResourceType(
                uint256(
                    S_ResourceUtils.stringToResourceType(
                        resourceType
                    )
                )
            );

        ResourceType localRType;

        if (
            rType ==
            CommonTypes.ResourceType.Water
        ) {

            localRType = ResourceType.Water;

        }
        else if (
            rType ==
            CommonTypes.ResourceType.Food
        ) {

            localRType = ResourceType.Food;

        }
        else if (
            rType ==
            CommonTypes.ResourceType.Medical
        ) {

            localRType = ResourceType.Medical;

        }
        else if (
            rType ==
            CommonTypes.ResourceType.Cloths
        ) {

            localRType = ResourceType.Cloths;

        }
        else {

            revert("Invalid resource type");
        }

        bool found = false;

        for (
            uint256 i = 0;
            i < demands.length;
            i++
        ) {

            if (
                demands[i].DNo == DNo &&
                demands[i].resourceType == localRType
            ) {

                require(
                    providers[demands[i].DID].wallet ==
                    msg.sender,
                    "Not authorized for this demand"
                );

                demands[i].criticality =
                    newCriticality;

                demands[i].updatedAt =
                    block.timestamp;

                emit DemandUpdated(
                    DNo,
                    demands[i].quantity,
                    newCriticality
                );

                found = true;

                break;
            }
        }

        require(
            found,
            "Demand not found"
        );
    }

    // ============================================================
    // VIEW TOTAL DEMAND NUMBERS
    // ============================================================

 function viewTotalDemandNos()
    external
    view
    returns (uint256)
{
    // --------------------------------------------------------
    // Owner: return total number of demand records
    // --------------------------------------------------------
    if (msg.sender == owner) {
        return demands.length;
    }

    // --------------------------------------------------------
    // Registered user: return only their demand records
    // --------------------------------------------------------
  
    string memory userDID = walletToDID[msg.sender];

    require(
        bytes(userDID).length > 0,
        "Caller is not a registered user"
    );

    uint256 totalUserDemands = 0;

    for (uint256 i = 0; i < demands.length; i++) {
        if (
            keccak256(bytes(demands[i].DID)) ==
            keccak256(bytes(userDID))
        ) {
            totalUserDemands++;
        }
    }

    return totalUserDemands;
}



    // ============================================================
    // VIEW DEMANDS BY DNO
    // ============================================================

    /*
     * Only the registered wallet belonging to that DNo's DID
     * can see the demand details.
     */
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
    uint256 demandsLength = demands.length;

    // ---------------------------------------------------------
    // ACCESS CONTROL
    // ---------------------------------------------------------
    // Owner can view any DNo.
    // Registered Demand Provider can view only its own DID.
    // ---------------------------------------------------------

    bool isOwner = msg.sender == owner;

    string memory callerDID;

    if (!isOwner) {
        callerDID = walletToDID[msg.sender];

        require(
            bytes(callerDID).length > 0,
            "Not a registered Demand Provider"
        );
    }

    // ---------------------------------------------------------
    // 1. Count matching demands
    // ---------------------------------------------------------

    uint256 count = 0;

    for (uint256 i = 0; i < demandsLength; ) {

        bool matchesDNo = demands[i].DNo == _DNo;

        if (matchesDNo) {

            // Owner can see all records for this DNo
            if (isOwner) {
                unchecked {
                    ++count;
                }
            }
            // Registered provider can see only its own records
            else if (
                keccak256(bytes(demands[i].DID)) ==
                keccak256(bytes(callerDID))
            ) {
                unchecked {
                    ++count;
                }
            }
        }

        unchecked {
            ++i;
        }
    }

    require(
        count > 0,
        "No demand found or unauthorized"
    );

    // ---------------------------------------------------------
    // 2. Allocate output arrays
    // ---------------------------------------------------------

    resourceTypes = new string[](count);
    quantities = new uint256[](count);
    criticalities = new uint8[](count);
    statuses = new string[](count);
    createdAts = new uint256[](count);
    updatedAts = new uint256[](count);

    // ---------------------------------------------------------
    // 3. Fill output arrays
    // ---------------------------------------------------------

    uint256 idx = 0;

    for (uint256 i = 0; i < demandsLength; ) {

        if (demands[i].DNo == _DNo) {

            bool authorized = isOwner;

            if (!isOwner) {
                authorized =
                    keccak256(bytes(demands[i].DID)) ==
                    keccak256(bytes(callerDID));
            }

            if (authorized) {

                // Set DID from first matching record
                if (idx == 0) {
                    DID = demands[i].DID;
                }

                resourceTypes[idx] =
                    resourceTypeToString(
                        demands[i].resourceType
                    );

                quantities[idx] =
                    demands[i].quantity;

                criticalities[idx] =
                    demands[i].criticality;

                statuses[idx] =
                    statusToString(
                        demands[i].status
                    );

                createdAts[idx] =
                    demands[i].createdAt;

                updatedAts[idx] =
                    demands[i].updatedAt;

                unchecked {
                    ++idx;
                }
            }
        }

        unchecked {
            ++i;
        }
    }
}
// ============================================================
// HELPER: Convert ResourceType enum to string
// ============================================================
function resourceTypeToString(ResourceType _type)
    internal
    pure
    returns (string memory)
{
    if (_type == ResourceType.Water) return "Water";
    if (_type == ResourceType.Food) return "Food";
    if (_type == ResourceType.Medical) return "Medical";
    if (_type == ResourceType.Cloths) return "Cloths";
    revert("Invalid resource type");
}

// ============================================================
// HELPER: Convert DemandStatus enum to string
// ============================================================
function statusToString(DemandStatus _status)
    internal
    pure
    returns (string memory)
{
    if (_status == DemandStatus.NF) return "NF";
    if (_status == DemandStatus.PF) return "PF";
    if (_status == DemandStatus.F) return "F";
    revert("Invalid demand status");
}
    // ============================================================
    // VIEW MY PROVIDER INFORMATION
    // ============================================================

    /*
     * Allows a registered wallet to see its own
     * Demand Provider information.
     */
    function viewMyProvider()
        external
        view
        onlyOwner
        returns (
            string memory DID,
            string memory name,
            address wallet
        )
    {

        string memory did =
            walletToDID[msg.sender];

        DemandProviderInfo
            storage provider =
                providers[did];

        return (
            provider.DID,
            provider.name,
            provider.wallet
        );
    }

    // ============================================================
    // CHECK WHETHER WALLET IS REGISTERED
    // ============================================================

    function isRegisteredProvider(
        address _wallet
    )
        external
        view
        returns (bool)
    {
        return walletRegistered[_wallet];
    }

    // ============================================================
    // GET DID FOR WALLET
    // ============================================================

    function getDIDByWallet(
        address _wallet
    )
        external
        view
        returns (string memory)
    {
        require(
            walletRegistered[_wallet],
            "Wallet not registered"
        );

        return walletToDID[_wallet];
    }

    // ============================================================
    // CHECK DID
    // ============================================================

    function isDIDRegistered(
        string calldata _DID
    )
        external
        view
        returns (bool)
    {
        return providers[_DID].exists;
    }

    // ============================================================
    // GET PROVIDER INFORMATION
    // ============================================================

    function getProvider(
        string calldata _DID
    )
        external
        view
        returns (
            string memory DID,
            string memory name,
            address wallet,
            bool exists
        )
    {

        require(
            providers[_DID].exists,
            "DID not registered"
        );

        DemandProviderInfo
            storage provider =
                providers[_DID];

        return (
            provider.DID,
            provider.name,
            provider.wallet,
            provider.exists
        );
    }

    // ============================================================
    // TOTAL REGISTERED PROVIDERS
    // ============================================================

    function totalProviders()
        external
        view
        returns (uint256)
    {
        return providerDIDs.length;
    }

    // ============================================================
    // GET PROVIDER DID BY INDEX
    // ============================================================

    function getProviderDIDByIndex(
        uint256 index
    )
        external
        view
        returns (string memory)
    {
        require(
            index < providerDIDs.length,
            "Invalid index"
        );

        return providerDIDs[index];
    }

    // ============================================================
    // GET PROVIDER WALLET
    // ============================================================

    function getProviderWallet(
        string calldata _DID
    )
        external
        view
        returns (address)
    {
        require(
            providers[_DID].exists,
            "DID not registered"
        );

        return providers[_DID].wallet;
    }

    // ============================================================
    // GET CRITICALITY DESCRIPTION
    // ============================================================

    function criticalityToString(
        uint8 criticality
    )
        public
        pure
        returns (string memory)
    {

        require(
            criticality >= 1 &&
            criticality <= 4,
            "Invalid criticality"
        );

        if (criticality == 1) {
            return "Low";
        }

        if (criticality == 2) {
            return "Moderate";
        }

        if (criticality == 3) {
            return "High";
        }

        return "Critical";
    }

    // ============================================================
    // GET MY DEMAND COUNT
    // ============================================================

    function viewMyDemandCount()
        external
        view
       onlyOwner
        returns (uint256 count)
    {

        string memory callerDID =
            walletToDID[msg.sender];

        for (
            uint256 i = 0;
            i < demands.length;
            i++
        ) {

            if (
                keccak256(
                    bytes(demands[i].DID)
                ) ==
                keccak256(
                    bytes(callerDID)
                )
            ) {

                count++;
            }
        }
    }
}