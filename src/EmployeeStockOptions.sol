// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;


/**
 * @title EmployeeStockOptions
 * @author Jay Makwana
 * @notice Employee Stock Option Plan (ESOP) Smart Contract
 * @dev Implements Silicon Valley standard: 4-year vesting with 1-year cliff
 * 
 * Key Features:
 * - 1-year cliff with 25% vesting
 * - Monthly vesting for remaining 36 months
 * - Multiple termination scenarios
 * - Exercise windows based on departure type
 * - Support for accelerated vesting (M&A events)
 * - Role-based access control
 */

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract EmployeeStockOptions {
    
    // ============================================
    // CONSTANTS & IMMUTABLES
    // ============================================
    
    uint256 public constant VESTING_DURATION = 4 * 365 days;  // 4 years total
    uint256 public constant CLIFF_DURATION = 365 days;        // 1 year cliff
    uint256 public constant CLIFF_PERCENT = 25;               // 25% vests at cliff
    uint256 public constant MONTHS_AFTER_CLIFF = 36;          // 36 months of monthly vesting
    uint256 public constant SECONDS_PER_MONTH = 30 days;      // Approximate month
    uint256 public constant OPTION_EXPIRY = 10 * 365 days;    // 10 year expiration
    uint256 public constant BASIS_POINTS = 10000;             // For percentage calculations
    
    // ============================================
    // ENUMS
    // ============================================
    
    enum EmployeeStatus {
        NotGranted,      // No options granted
        Active,          // Currently employed
        Terminated,      // Terminated (for cause or without)
        Resigned,        // Voluntary resignation
        GoodLeaver       // Retirement, disability, etc.
    }
    
    enum TerminationType {
        ForCause,        // Bad leaver - immediate forfeiture
        WithoutCause,    // Layoff - standard window
        GoodLeaver,      // Extended window
        Resignation      // Voluntary - standard window
    }
    
    enum VestingStatus {
        Unvested,
        Vesting,
        FullyVested,
        Exercised,
        Expired,
        Forfeited
    }
    
    // ============================================
    // STRUCTS
    // ============================================
    
    /**
     * @notice Individual employee option grant
     * @dev Tracks all aspects of an employee's equity compensation
     */
    struct OptionGrant {
        uint256 grantNumber;           // Unique grant ID
        address employee;              // Employee wallet address
        uint256 optionsGranted;        // Total options in grant
        uint256 strikePrice;           // Exercise price per option
        uint256 grantDate;             // When options were granted
        uint256 vestingStartDate;      // When vesting begins (can be future)
        uint256 cliffDate;             // When cliff vesting occurs
        uint256 fullyVestedDate;       // When 100% vested
        uint256 expirationDate;        // When options expire
        uint256 optionsVested;         // Currently vested options
        uint256 optionsExercised;      // Options already exercised
        uint256 optionsForfeited;      // Options forfeited
        EmployeeStatus status;         // Current employment status
        uint256 terminationDate;       // When employment ended (if applicable)
        uint256 exerciseDeadline;      // Last date to exercise after termination
        bool isEarlyExercisable;       // Whether can exercise before vesting
        bool hasAcceleration;          // Whether eligible for acceleration
    }
    
    /**
     * @notice Company-wide ESOP configuration
     */
    struct ESOPConfig {
        address companyToken;          // Token representing company shares
        address exerciseCurrency;      // Currency for exercise payment (USDC, etc.)
        address treasury;              // Where exercise payments go
        uint256 totalPoolSize;         // Total options authorized
        uint256 optionsAllocated;      // Options granted to employees
        uint256 optionsExercised;      // Total exercised across all employees
        uint256 optionsForfeited;      // Total forfeited (returned to pool)
        uint256 defaultStrikePrice;    // Default strike for new grants
        uint256 postTerminationWindow; // Days to exercise after leaving (default 90)
        bool allowEarlyExercise;       // Whether to allow 83(b) elections
        bool accelerationEnabled;      // Whether M&A acceleration is active
    }
    
    /**
     * @notice Vesting acceleration event (for M&A)
     */
    struct AccelerationEvent {
        string eventType;              // "SingleTrigger" or "DoubleTrigger"
        uint256 accelerationPercent;   // Percentage of unvested that accelerates
        uint256 eventDate;             // When acceleration triggered
        bool isActive;                 // Whether currently active
    }
    
    // ============================================
    // STATE VARIABLES
    // ============================================
    
    // Core configuration
    ESOPConfig public esopConfig;
    
    // Grant tracking
    mapping(address => OptionGrant[]) public employeeGrants;
    mapping(uint256 => OptionGrant) public grantById;
    uint256 public nextGrantId = 1;
    
    // Employee registry
    mapping(address => bool) public isEmployee;
    mapping(address => EmployeeStatus) public employeeStatus;
    address[] public allEmployees;
    
    // Vesting calculations cache (gas optimization)
    mapping(address => uint256) private lastVestingCalculation;
    mapping(address => uint256) private cachedVestedAmount;
    
    // Role management
    address public admin;
    mapping(address => bool) public isHR;
    mapping(address => bool) public isExecutive;
    
    // Acceleration events
    AccelerationEvent public currentAcceleration;
    
    // Exercise tracking for tax reporting
    mapping(address => uint256) public totalExerciseValue;
    mapping(uint256 => uint256) public yearlyExerciseVolume;
    
    // ============================================
    // EVENTS
    // ============================================
    
    event OptionsGranted(
        address indexed employee,
        uint256 indexed grantId,
        uint256 optionsGranted,
        uint256 strikePrice,
        uint256 vestingStartDate
    );
    
    event OptionsVested(
        address indexed employee,
        uint256 indexed grantId,
        uint256 newlyVested,
        uint256 totalVested
    );
    
    event OptionsExercised(
        address indexed employee,
        uint256 indexed grantId,
        uint256 optionsExercised,
        uint256 exercisePrice,
        uint256 totalPaid
    );
    
    event EmployeeTerminated(
        address indexed employee,
        TerminationType indexed terminationType,
        uint256 vestedOptions,
        uint256 forfeitedOptions,
        uint256 exerciseDeadline
    );
    
    event OptionsForfeited(
        address indexed employee,
        uint256 indexed grantId,
        uint256 optionsForfeited
    );
    
    event AccelerationTriggered(
        string eventType,
        uint256 accelerationPercent,
        uint256 affectedEmployees
    );
    
    event PoolIncreased(
        uint256 oldSize,
        uint256 newSize,
        uint256 addedOptions
    );
    
    event StrikePriceUpdated(
        uint256 indexed grantId,
        uint256 oldPrice,
        uint256 newPrice,
        string reason
    );
    
    // ============================================
    // MODIFIERS
    // ============================================
    
    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin");
        _;
    }
    
    modifier onlyHR() {
        require(isHR[msg.sender] || msg.sender == admin, "Only HR or admin");
        _;
    }
    
    modifier onlyExecutive() {
        require(isExecutive[msg.sender] || msg.sender == admin, "Only executive or admin");
        _;
    }
    
    modifier onlyEmployee() {
        require(isEmployee[msg.sender], "Only employees");
        _;
    }
    
    modifier validAddress(address _addr) {
        require(_addr != address(0), "Invalid address");
        _;
    }
    
    // ============================================
    // CONSTRUCTOR
    // ============================================
    
    constructor(
        address _companyToken,
        address _exerciseCurrency,
        address _treasury,
        uint256 _totalPoolSize,
        uint256 _defaultStrikePrice
    ) {
        require(_companyToken != address(0), "Invalid token");
        require(_exerciseCurrency != address(0), "Invalid currency");
        require(_treasury != address(0), "Invalid treasury");
        require(_totalPoolSize > 0, "Invalid pool size");
        require(_defaultStrikePrice > 0, "Invalid strike price");
        
        admin = msg.sender;
        
        esopConfig = ESOPConfig({
            companyToken: _companyToken,
            exerciseCurrency: _exerciseCurrency,
            treasury: _treasury,
            totalPoolSize: _totalPoolSize,
            optionsAllocated: 0,
            optionsExercised: 0,
            optionsForfeited: 0,
            defaultStrikePrice: _defaultStrikePrice,
            postTerminationWindow: 90 days,
            allowEarlyExercise: false,
            accelerationEnabled: false
        });
    }
    
    // ============================================
    // GRANT MANAGEMENT FUNCTIONS
    // ============================================
    
    /**
     * @notice Grant stock options to an employee
     * @param _employee Address of the employee
     * @param _optionsAmount Number of options to grant
     * @param _customStrikePrice Custom strike price (0 to use default)
     * @param _vestingStartDate When vesting begins (0 for immediate)
     */
    function grantOptions(
        address _employee,
        uint256 _optionsAmount,
        uint256 _customStrikePrice,
        uint256 _vestingStartDate
    ) external onlyHR validAddress(_employee) {
        require(_optionsAmount > 0, "Invalid amount");
        require(
            esopConfig.optionsAllocated + _optionsAmount <= esopConfig.totalPoolSize,
            "Exceeds pool size"
        );
        
        // Use default strike if not specified
        uint256 strikePrice = _customStrikePrice > 0 ? 
            _customStrikePrice : esopConfig.defaultStrikePrice;
        
        // Use current time if start date not specified
        uint256 vestingStart = _vestingStartDate > block.timestamp ? 
            _vestingStartDate : block.timestamp;
        
        // Calculate key dates
        uint256 cliffDate = vestingStart + CLIFF_DURATION;
        uint256 fullyVestedDate = vestingStart + VESTING_DURATION;
        uint256 expirationDate = vestingStart + OPTION_EXPIRY;
        
        // Create grant
        OptionGrant memory newGrant = OptionGrant({
            grantNumber: nextGrantId++,
            employee: _employee,
            optionsGranted: _optionsAmount,
            strikePrice: strikePrice,
            grantDate: block.timestamp,
            vestingStartDate: vestingStart,
            cliffDate: cliffDate,
            fullyVestedDate: fullyVestedDate,
            expirationDate: expirationDate,
            optionsVested: 0,
            optionsExercised: 0,
            optionsForfeited: 0,
            status: EmployeeStatus.Active,
            terminationDate: 0,
            exerciseDeadline: 0,
            isEarlyExercisable: esopConfig.allowEarlyExercise,
            hasAcceleration: false
        });
        
        // Update state
        employeeGrants[_employee].push(newGrant);
        grantById[newGrant.grantNumber] = newGrant;
        
        if (!isEmployee[_employee]) {
            isEmployee[_employee] = true;
            employeeStatus[_employee] = EmployeeStatus.Active;
            allEmployees.push(_employee);
        }
        
        esopConfig.optionsAllocated += _optionsAmount;
        
        emit OptionsGranted(
            _employee,
            newGrant.grantNumber,
            _optionsAmount,
            strikePrice,
            vestingStart
        );
    }
    
    /**
     * @notice Calculate vested options for an employee
     * @param _employee Address of the employee
     * @return totalVested Total vested across all grants
     */
    function calculateVestedOptions(address _employee) 
        public 
        view 
        returns (uint256 totalVested) 
    {
        OptionGrant[] memory grants = employeeGrants[_employee];
        
        for (uint256 i = 0; i < grants.length; i++) {
            OptionGrant memory grant = grants[i];
            
            // Skip if forfeited or expired
            if (grant.status == EmployeeStatus.Terminated && 
                block.timestamp > grant.exerciseDeadline) {
                continue;
            }
            
            uint256 vested = _calculateVestingForGrant(grant);
            totalVested += vested;
        }
        
        return totalVested;
    }
    
    /**
     * @notice Internal vesting calculation for a single grant
     */
    function _calculateVestingForGrant(OptionGrant memory grant) 
        private 
        view 
        returns (uint256) 
    {
        // Not started yet
        if (block.timestamp < grant.vestingStartDate) {
            return 0;
        }
        
        // Fully vested
        if (block.timestamp >= grant.fullyVestedDate) {
            return grant.optionsGranted;
        }
        
        uint256 timeElapsed = block.timestamp - grant.vestingStartDate;
        
        // Before cliff - nothing vested
        if (timeElapsed < CLIFF_DURATION) {
            return 0;
        }
        
        // Calculate vested amount
        // Cliff vesting: 25% of total
        uint256 cliffVested = (grant.optionsGranted * CLIFF_PERCENT) / 100;
        
        // If exactly at cliff
        if (timeElapsed == CLIFF_DURATION) {
            return cliffVested;
        }
        
        // Post-cliff monthly vesting
        uint256 monthsAfterCliff = (timeElapsed - CLIFF_DURATION) / SECONDS_PER_MONTH;
        if (monthsAfterCliff >= MONTHS_AFTER_CLIFF) {
            return grant.optionsGranted; // Fully vested
        }
        
        // Monthly vesting calculation
        uint256 remainingOptions = grant.optionsGranted - cliffVested;
        uint256 monthlyVested = (remainingOptions * monthsAfterCliff) / MONTHS_AFTER_CLIFF;
        
        return cliffVested + monthlyVested;
    }
    
    // ============================================
    // EXERCISE FUNCTIONS
    // ============================================
    
    /**
     * @notice Exercise vested stock options
     * @param _grantId ID of the grant to exercise from
     * @param _optionsToExercise Number of options to exercise
     */
    function exerciseOptions(
        uint256 _grantId,
        uint256 _optionsToExercise
    ) external onlyEmployee {
        OptionGrant storage grant = grantById[_grantId];
        require(grant.employee == msg.sender, "Not your grant");
        require(grant.status != EmployeeStatus.NotGranted, "Invalid grant");
        require(_optionsToExercise > 0, "Invalid amount");
        
        // Check expiration
        require(block.timestamp <= grant.expirationDate, "Options expired");
        if (grant.status != EmployeeStatus.Active) {
            require(block.timestamp <= grant.exerciseDeadline, "Exercise window closed");
        }
        
        // Calculate exercisable options
        uint256 vested = _calculateVestingForGrant(grant);
        uint256 exercisable = vested - grant.optionsExercised;
        require(_optionsToExercise <= exercisable, "Exceeds exercisable");
        
        // Calculate payment
        uint256 totalPayment = _optionsToExercise * grant.strikePrice;
        
        // Transfer payment from employee to treasury
        IERC20(esopConfig.exerciseCurrency).transferFrom(
            msg.sender,
            esopConfig.treasury,
            totalPayment
        );
        
        // Transfer option tokens to employee
        IERC20(esopConfig.companyToken).transfer(
            msg.sender,
            _optionsToExercise
        );
        
        // Update grant
        grant.optionsExercised += _optionsToExercise;
        grant.optionsVested = vested;
        
        // Update global stats
        esopConfig.optionsExercised += _optionsToExercise;
        totalExerciseValue[msg.sender] += totalPayment;
        yearlyExerciseVolume[_getCurrentYear()] += _optionsToExercise;
        
        emit OptionsExercised(
            msg.sender,
            _grantId,
            _optionsToExercise,
            grant.strikePrice,
            totalPayment
        );
    }
    
    /**
     * @notice Early exercise for 83(b) election
     * @dev Only available if enabled by company
     */
    function earlyExercise(
        uint256 _grantId,
        uint256 _optionsToExercise
    ) external onlyEmployee {
        require(esopConfig.allowEarlyExercise, "Early exercise disabled");
        
        OptionGrant storage grant = grantById[_grantId];
        require(grant.employee == msg.sender, "Not your grant");
        require(grant.isEarlyExercisable, "Grant not early exercisable");
        require(block.timestamp <= grant.grantDate + 30 days, "83(b) window closed");
        
        // Can exercise unvested options
        uint256 exercisable = grant.optionsGranted - grant.optionsExercised;
        require(_optionsToExercise <= exercisable, "Exceeds available");
        
        // Rest of exercise logic similar to regular exercise
        uint256 totalPayment = _optionsToExercise * grant.strikePrice;
        
        IERC20(esopConfig.exerciseCurrency).transferFrom(
            msg.sender,
            esopConfig.treasury,
            totalPayment
        );
        
        // Note: In real implementation, would need vesting restrictions on tokens
        IERC20(esopConfig.companyToken).transfer(
            msg.sender,
            _optionsToExercise
        );
        
        grant.optionsExercised += _optionsToExercise;
        esopConfig.optionsExercised += _optionsToExercise;
        
        emit OptionsExercised(
            msg.sender,
            _grantId,
            _optionsToExercise,
            grant.strikePrice,
            totalPayment
        );
    }
    
    // ============================================
    // TERMINATION FUNCTIONS
    // ============================================
    
    /**
     * @notice Terminate an employee
     * @param _employee Address of employee
     * @param _terminationType Type of termination
     */
    function terminateEmployee(
        address _employee,
        TerminationType _terminationType
    ) external onlyExecutive {
        require(isEmployee[_employee], "Not an employee");
        require(employeeStatus[_employee] == EmployeeStatus.Active, "Not active");
        
        OptionGrant[] storage grants = employeeGrants[_employee];
        uint256 totalVested = 0;
        uint256 totalForfeited = 0;
        
        for (uint256 i = 0; i < grants.length; i++) {
            OptionGrant storage grant = grants[i];
            
            // Calculate vested at termination
            uint256 vested = _calculateVestingForGrant(grant);
            grant.optionsVested = vested;
            
            // Calculate forfeited
            uint256 forfeited = grant.optionsGranted - vested;
            grant.optionsForfeited = forfeited;
            
            totalVested += vested;
            totalForfeited += forfeited;
            
            // Set termination date and exercise deadline
            grant.terminationDate = block.timestamp;
            
            if (_terminationType == TerminationType.ForCause) {
                grant.exerciseDeadline = block.timestamp; // Immediate
                grant.status = EmployeeStatus.Terminated;
            } else if (_terminationType == TerminationType.WithoutCause || 
                      _terminationType == TerminationType.Resignation) {
                grant.exerciseDeadline = block.timestamp + esopConfig.postTerminationWindow;
                grant.status = EmployeeStatus.Terminated;
            } else if (_terminationType == TerminationType.GoodLeaver) {
                grant.exerciseDeadline = block.timestamp + (esopConfig.postTerminationWindow * 2);
                grant.status = EmployeeStatus.GoodLeaver;
            }
        }
        
        // Update employee status
        if (_terminationType == TerminationType.Resignation) {
            employeeStatus[_employee] = EmployeeStatus.Resigned;
        } else if (_terminationType == TerminationType.GoodLeaver) {
            employeeStatus[_employee] = EmployeeStatus.GoodLeaver;
        } else {
            employeeStatus[_employee] = EmployeeStatus.Terminated;
        }
        
        // Return forfeited options to pool
        esopConfig.optionsAllocated -= totalForfeited;
        esopConfig.optionsForfeited += totalForfeited;
        
        emit EmployeeTerminated(
            _employee,
            _terminationType,
            totalVested,
            totalForfeited,
            grants[0].exerciseDeadline
        );
    }
    
    /**
     * @notice Employee voluntary resignation
     */
    function resign() external onlyEmployee {
        require(employeeStatus[msg.sender] == EmployeeStatus.Active, "Not active");
        
        // Process as resignation
        OptionGrant[] storage grants = employeeGrants[msg.sender];
        uint256 totalVested = 0;
        uint256 totalForfeited = 0;
        
        for (uint256 i = 0; i < grants.length; i++) {
            OptionGrant storage grant = grants[i];
            
            uint256 vested = _calculateVestingForGrant(grant);
            grant.optionsVested = vested;
            
            uint256 forfeited = grant.optionsGranted - vested;
            grant.optionsForfeited = forfeited;
            
            totalVested += vested;
            totalForfeited += forfeited;
            
            grant.terminationDate = block.timestamp;
            grant.exerciseDeadline = block.timestamp + esopConfig.postTerminationWindow;
            grant.status = EmployeeStatus.Resigned;
        }
        
        employeeStatus[msg.sender] = EmployeeStatus.Resigned;
        esopConfig.optionsAllocated -= totalForfeited;
        esopConfig.optionsForfeited += totalForfeited;
        
        emit EmployeeTerminated(
            msg.sender,
            TerminationType.Resignation,
            totalVested,
            totalForfeited,
            grants[0].exerciseDeadline
        );
    }
    
    // ============================================
    // ACCELERATION FUNCTIONS (M&A)
    // ============================================
    
    /**
     * @notice Trigger acceleration event (for M&A)
     * @param _eventType "SingleTrigger" or "DoubleTrigger"
     * @param _accelerationPercent Percentage of unvested to accelerate (0-100)
     */
    function triggerAcceleration(
        string memory _eventType,
        uint256 _accelerationPercent
    ) external onlyAdmin {
        require(_accelerationPercent <= 100, "Invalid percentage");
        require(esopConfig.accelerationEnabled, "Acceleration disabled");
        
        currentAcceleration = AccelerationEvent({
            eventType: _eventType,
            accelerationPercent: _accelerationPercent,
            eventDate: block.timestamp,
            isActive: true
        });
        
        // Apply acceleration to all active employees
        uint256 affectedCount = 0;
        for (uint256 i = 0; i < allEmployees.length; i++) {
            address employee = allEmployees[i];
            if (employeeStatus[employee] == EmployeeStatus.Active) {
                _applyAcceleration(employee, _accelerationPercent);
                affectedCount++;
            }
        }
        
        emit AccelerationTriggered(_eventType, _accelerationPercent, affectedCount);
    }
    
    /**
     * @notice Apply acceleration to specific employee
     */
    function _applyAcceleration(
        address _employee,
        uint256 _accelerationPercent
    ) private {
        OptionGrant[] storage grants = employeeGrants[_employee];
        
        for (uint256 i = 0; i < grants.length; i++) {
            OptionGrant storage grant = grants[i];
            
            uint256 currentVested = _calculateVestingForGrant(grant);
            uint256 unvested = grant.optionsGranted - currentVested;
            uint256 acceleratedAmount = (unvested * _accelerationPercent) / 100;
            
            grant.optionsVested = currentVested + acceleratedAmount;
            grant.hasAcceleration = true;
        }
    }
    
    // ============================================
    // ADMIN FUNCTIONS
    // ============================================
    
    /**
     * @notice Increase the option pool size
     * @param _additionalOptions Number of options to add
     */
    function increaseOptionPool(uint256 _additionalOptions) external onlyAdmin {
        require(_additionalOptions > 0, "Invalid amount");
        
        uint256 oldSize = esopConfig.totalPoolSize;
        esopConfig.totalPoolSize += _additionalOptions;
        
        // Transfer additional tokens to contract
        IERC20(esopConfig.companyToken).transferFrom(
            msg.sender,
            address(this),
            _additionalOptions
        );
        
        emit PoolIncreased(oldSize, esopConfig.totalPoolSize, _additionalOptions);
    }
    
    /**
     * @notice Update default strike price (for new grants)
     * @param _newPrice New default strike price
     */
    function updateDefaultStrikePrice(uint256 _newPrice) external onlyAdmin {
        require(_newPrice > 0, "Invalid price");
        esopConfig.defaultStrikePrice = _newPrice;
    }
    
    /**
     * @notice Reprice existing grants (e.g., after down round)
     * @param _grantId Grant to reprice
     * @param _newStrikePrice New strike price
     * @param _reason Reason for repricing
     */
    function repriceGrant(
        uint256 _grantId,
        uint256 _newStrikePrice,
        string memory _reason
    ) external onlyAdmin {
        require(_newStrikePrice > 0, "Invalid price");
        
        OptionGrant storage grant = grantById[_grantId];
        require(grant.grantNumber == _grantId, "Invalid grant");
        
        uint256 oldPrice = grant.strikePrice;
        grant.strikePrice = _newStrikePrice;
        
        emit StrikePriceUpdated(_grantId, oldPrice, _newStrikePrice, _reason);
    }
    
    /**
     * @notice Add HR role
     */
    function addHR(address _hr) external onlyAdmin validAddress(_hr) {
        isHR[_hr] = true;
    }
    
    /**
     * @notice Add Executive role
     */
    function addExecutive(address _executive) external onlyAdmin validAddress(_executive) {
        isExecutive[_executive] = true;
    }
    
    /**
     * @notice Update treasury address
     */
    function updateTreasury(address _newTreasury) external onlyAdmin validAddress(_newTreasury) {
        esopConfig.treasury = _newTreasury;
    }
    
    /**
     * @notice Enable/disable early exercise
     */
    function setEarlyExercise(bool _enabled) external onlyAdmin {
        esopConfig.allowEarlyExercise = _enabled;
    }
    
    /**
     * @notice Enable/disable acceleration
     */
    function setAcceleration(bool _enabled) external onlyAdmin {
        esopConfig.accelerationEnabled = _enabled;
    }
    
    /**
     * @notice Update post-termination exercise window
     */
    function updatePostTerminationWindow(uint256 _days) external onlyAdmin {
        require(_days > 0 && _days <= 365, "Invalid window");
        esopConfig.postTerminationWindow = _days * 1 days;
    }
    
    // ============================================
    // VIEW FUNCTIONS
    // ============================================
    
    /**
     * @notice Get employee's complete option status
     */
    function getEmployeeOptionStatus(address _employee) 
        external 
        view 
        returns (
            uint256 totalGranted,
            uint256 totalVested,
            uint256 totalExercised,
            uint256 totalExercisable,
            uint256 totalForfeited,
            EmployeeStatus status
        ) 
    {
        OptionGrant[] memory grants = employeeGrants[_employee];
        
        for (uint256 i = 0; i < grants.length; i++) {
            OptionGrant memory grant = grants[i];
            totalGranted += grant.optionsGranted;
            totalVested += _calculateVestingForGrant(grant);
            totalExercised += grant.optionsExercised;
            totalForfeited += grant.optionsForfeited;
        }
        
        totalExercisable = totalVested - totalExercised;
        status = employeeStatus[_employee];
    }
    
    /**
     * @notice Get specific grant details
     */
    function getGrantDetails(uint256 _grantId) 
        external 
        view 
        returns (OptionGrant memory) 
    {
        return grantById[_grantId];
    }
    
    /**
     * @notice Get all grants for an employee
     */
    function getEmployeeGrants(address _employee) 
        external 
        view 
        returns (OptionGrant[] memory) 
    {
        return employeeGrants[_employee];
    }
    
    /**
     * @notice Get vesting schedule for next 12 months
     */
    function getVestingSchedule(address _employee) 
        external 
        view 
        returns (uint256[12] memory monthlyVesting) 
    {
        OptionGrant[] memory grants = employeeGrants[_employee];
        
        for (uint256 month = 0; month < 12; month++) {
            uint256 futureTime = block.timestamp + (month * SECONDS_PER_MONTH);
            
            for (uint256 i = 0; i < grants.length; i++) {
                // Simulate vesting at future time
                uint256 vestedAtTime = _calculateVestingAtTime(grants[i], futureTime);
                uint256 vestedNow = _calculateVestingForGrant(grants[i]);
                monthlyVesting[month] += vestedAtTime - vestedNow;
            }
        }
    }
    
    /**
     * @notice Calculate vesting at specific time
     */
    function _calculateVestingAtTime(
        OptionGrant memory grant,
        uint256 _time
    ) private pure returns (uint256) {
        if (_time < grant.vestingStartDate) return 0;
        if (_time >= grant.fullyVestedDate) return grant.optionsGranted;
        
        uint256 timeElapsed = _time - grant.vestingStartDate;
        
        if (timeElapsed < CLIFF_DURATION) return 0;
        
        uint256 cliffVested = (grant.optionsGranted * CLIFF_PERCENT) / 100;
        
        if (timeElapsed == CLIFF_DURATION) return cliffVested;
        
        uint256 monthsAfterCliff = (timeElapsed - CLIFF_DURATION) / SECONDS_PER_MONTH;
        if (monthsAfterCliff >= MONTHS_AFTER_CLIFF) return grant.optionsGranted;
        
        uint256 remainingOptions = grant.optionsGranted - cliffVested;
        uint256 monthlyVested = (remainingOptions * monthsAfterCliff) / MONTHS_AFTER_CLIFF;
        
        return cliffVested + monthlyVested;
    }
    
    /**
     * @notice Get company-wide statistics
     */
    function getCompanyStatistics() 
        external 
        view 
        returns (
            uint256 totalPool,
            uint256 allocated,
            uint256 available,
            uint256 exercised,
            uint256 forfeited,
            uint256 activeEmployees,
            uint256 totalEmployees
        ) 
    {
        totalPool = esopConfig.totalPoolSize;
        allocated = esopConfig.optionsAllocated;
        available = totalPool - allocated;
        exercised = esopConfig.optionsExercised;
        forfeited = esopConfig.optionsForfeited;
        totalEmployees = allEmployees.length;
        
        for (uint256 i = 0; i < allEmployees.length; i++) {
            if (employeeStatus[allEmployees[i]] == EmployeeStatus.Active) {
                activeEmployees++;
            }
        }
    }
    
    /**
     * @notice Get current year for tax tracking
     */
    function _getCurrentYear() private view returns (uint256) {
        return block.timestamp / 365 days;
    }
}

