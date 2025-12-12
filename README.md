# Employee Stock Options (ESOP) Smart Contract

A comprehensive blockchain-based employee equity compensation system implementing the **Silicon Valley gold standard**: 4-year vesting with a 1-year cliff, designed for startups and tech companies managing employee stock option plans.

## 📊 Why Employee Stock Options Matter

Employee stock options are a cornerstone of startup compensation, allowing companies to:
- **Attract Top Talent**: Compete with larger companies despite limited cash
- **Align Incentives**: Give employees ownership stake in company success
- **Preserve Cash**: Compensate with future equity instead of current cash
- **Retain Employees**: Vesting schedules encourage long-term commitment

This smart contract brings transparency, automation, and trust to the traditionally opaque world of employee equity compensation.

## 🎯 The Standard: 4-Year Vesting with 1-Year Cliff

Our implementation follows the industry standard adopted by companies from early-stage startups to tech giants:

- **1-Year Cliff**: Protects company from early departures - 25% vests after first anniversary
- **Monthly Vesting Thereafter**: 1/48th of total grant vests each month for remaining 36 months
- **Exercise Windows**: Post-employment exercise periods based on departure type
- **Strike Price Flexibility**: Supports 409A valuations and market pricing
- **ISO/NSO Support**: Compatible with both Incentive and Non-Qualified Stock Options

## 🎯 Key Features for Modern Equity Compensation

### Employee Equity Management
- **Individual Option Grants**: Personalized strike prices and grant amounts
- **Vesting Schedules**: Automated tracking of earned vs. unearned options
- **Exercise Mechanics**: Seamless conversion of vested options to shares
- **Tax Optimization**: Supports early exercise and 83(b) elections
- **Cap Table Integration**: Real-time equity ownership tracking

### Company Administration
- **Options Pool Management**: Track authorized vs. granted options
- **HR Portal**: Dedicated role for granting and managing options
- **Executive Controls**: Termination and acceleration decisions
- **Treasury Management**: Automated collection of exercise proceeds
- **Dilution Tracking**: Monitor equity distribution across employees

### Departure Scenarios (Real-World Tested)
- **Termination for Cause**: Protects company with immediate forfeiture
- **Layoffs/Without Cause**: Fair 90-day exercise window
- **Good Leavers**: Extended windows for retirees and special cases
- **Resignation**: Standard treatment for voluntary departures
- **Death & Disability**: Special provisions for life events

### M&A and Liquidity Events
- **Single-Trigger Acceleration**: Optional immediate vesting on acquisition
- **Double-Trigger Acceleration**: Vesting on acquisition + termination
- **Change of Control**: Configurable acceleration percentages
- **Cash-Out Options**: Support for cash settlements in acquisitions
- **Repricing Mechanisms**: Adjust strike prices when needed

## 🏗️ Contract Architecture

```
EmployeeStockOptions
├── Initialization
│   └── initialize(companyToken, exerciseToken, treasury, pool, max)
├── HR Functions (HR_ROLE)
│   └── grantOptions(employee, amount, price, startDate)
├── Executive Functions (EXECUTIVE_ROLE)
│   ├── terminateEmployee(employee, terminationType)
│   └── accelerateVesting(employee, percent, reason)
├── Employee Functions
│   ├── exerciseOptions(amount)
│   ├── updateVestedOptions()
│   └── resign()
├── View Functions
│   ├── calculateVestedOptions(employee)
│   ├── getExercisableOptions(employee)
│   ├── getGrantDetails(employee)
│   ├── getVestingMilestones(employee)
│   └── getCompanyStats()
└── Admin Functions (DEFAULT_ADMIN_ROLE)
    ├── setAcceleratedVesting(enabled)
    ├── updatePostTerminationWindow(days)
    ├── updateTreasury(address)
    └── increaseOptionsPool(amount)
```

## 📋 Vesting Schedule Example

For a **100,000 option grant** starting on Jan 1, 2024:

| Date | Months | Event | Vested | Percentage |
|------|--------|-------|--------|------------|
| Jan 1, 2024 | 0 | Grant Date | 0 | 0% |
| Jul 1, 2024 | 6 | Mid-Cliff | 0 | 0% |
| Jan 1, 2025 | 12 | **Cliff Vesting** | 25,000 | 25% |
| Feb 1, 2025 | 13 | Monthly | 27,083 | 27.08% |
| Jul 1, 2025 | 18 | Monthly | 37,500 | 37.5% |
| Jan 1, 2026 | 24 | 2 Years | 50,000 | 50% |
| Jan 1, 2027 | 36 | 3 Years | 75,000 | 75% |
| Jan 1, 2028 | 48 | **Fully Vested** | 100,000 | 100% |

## 🏢 Real-World Use Cases

### Early-Stage Startup (Seed/Series A)
```solidity
// Founding engineer: Large grant, low strike price
grantOptions(engineer, 200_000e18, 0.10e18, startDate);  // 2% equity

// Early employee: Significant upside potential
grantOptions(designer, 50_000e18, 0.50e18, startDate);   // 0.5% equity
```

### Growth-Stage Company (Series B/C)
```solidity
// Senior hire: Market compensation
grantOptions(vpEngineering, 100_000e18, 25e18, startDate); // $25 strike

// Standard employee: Competitive package
grantOptions(developer, 25_000e18, 25e18, startDate);      // 0.25% equity
```

### Pre-IPO Company
```solidity
// Executive hire: High value, high strike
grantOptions(cfo, 500_000e18, 100e18, startDate);          // $100 strike

// Late-stage employee: Liquid equity
grantOptions(analyst, 10_000e18, 100e18, startDate);       // 0.1% equity
```

## 💰 Exercise Economics

### Example: Engineering Hire at Series A Startup

**Grant Details:**
- Options Granted: 100,000
- Strike Price: $1.00
- Current FMV: $10.00
- Vested Options: 25,000 (after 1 year)

**Exercise Scenarios:**

1. **Exercise at Grant** (83b Election):
   - Cost: $100,000 × $1 = $100,000
   - Tax: $0 (no spread)
   - Risk: High (company may fail)
   - Benefit: Capital gains treatment

2. **Exercise at Cliff**:
   - Cost: $25,000 × $1 = $25,000
   - Tax: ($10 - $1) × 25,000 = $225,000 taxable income
   - Benefit: Own shares earlier

3. **Exercise at Exit** (Acquisition at $50/share):
   - Cost: $100,000 × $1 = $100,000
   - Proceeds: $100,000 × $50 = $5,000,000
   - Net Gain: $4,900,000

## 🚀 Installation & Setup

### Prerequisites
- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- Node.js 16+ (optional)

### Quick Start

1. Clone the repository:
```bash
git clone <repository-url>
cd employee-stock-options
```

2. Install dependencies:
```bash
forge install
```

3. Run tests:
```bash
forge test
```

