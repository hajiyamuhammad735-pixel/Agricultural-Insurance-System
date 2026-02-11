## Overview

This PR introduces the core smart contracts for a decentralized parametric crop insurance platform. The system enables farmers to purchase insurance policies that automatically trigger payouts based on verifiable weather data, eliminating traditional claim processing delays.

## Changes

### New Contracts

#### 1. Weather Oracle Integration (`weather-oracle-integration.clar`)
A comprehensive weather data management contract with the following features:

- **Location Registry**: Register and manage agricultural locations with geographic coordinates
- **Oracle Authorization**: Multi-oracle support with authorization and revocation mechanisms
- **Weather Data Collection**: Store rainfall, temperature, and humidity data with verification
- **Drought Detection**: Track cumulative rainfall over 30-day periods with configurable thresholds
- **Flood Detection**: Monitor extreme rainfall events exceeding 200mm/24hrs
- **Alert System**: Automated weather alert generation for drought and flood conditions
- **Data Validation**: Input validation and trusted oracle verification

**Key Functions**:
- `register-location`: Register new agricultural locations
- `authorize-oracle` / `revoke-oracle`: Manage trusted data providers
- `submit-weather-data`: Record verified weather observations
- `update-rainfall-accumulation`: Track drought conditions over time
- `check-drought-condition` / `check-flood-condition`: Evaluate trigger conditions

#### 2. Automated Claim Processing (`automated-claim-processing.clar`)
A complete parametric insurance lifecycle management contract:

- **Policy Creation**: Create customizable insurance policies with coverage amounts and trigger thresholds
- **Premium Collection**: Automated premium collection and reserve pool management
- **Parametric Triggers**: Configurable trigger types (drought, flood) with threshold-based activation
- **Claim Filing**: Policy holders can file claims when trigger conditions are met
- **Automated Payouts**: Contract-based claim approval and immediate fund disbursement
- **Policy Management**: Track policy status, history, and holder portfolios
- **Severity-Based Payouts**: Configurable payout multipliers (50%-150%) based on event severity

**Key Functions**:
- `create-policy`: Purchase new insurance policy with premium payment
- `file-claim`: Submit claim when parametric triggers are met
- `process-claim`: Automated claim evaluation and payout execution
- `cancel-policy`: Policy holder cancellation option
- `add-to-reserve`: Add funds to insurance reserve pool

### Contract Statistics

- **weather-oracle-integration.clar**: 318 lines
- **automated-claim-processing.clar**: 372 lines
- **Total**: 690 lines of production Clarity code

### Technical Implementation

**Data Structures**:
- Location registry with GPS coordinates
- Weather data maps indexed by location and date
- Policy records with trigger configurations
- Claim history and payout tracking
- Oracle authorization and reporting metrics

**Security Features**:
- Owner/admin authorization checks
- Input validation for all public functions
- Policy holder verification for claims
- Reserve pool balance verification before payouts
- Oracle authorization requirements for data submission

**Integration Points**:
- Contracts are designed to work together but remain independent
- Weather oracle data can be queried by claim processing contract
- No cross-contract calls to maintain simplicity
- Common trigger threshold patterns between contracts

## Testing

All contracts pass `clarinet check` validation with:
- ✅ 0 errors
- ⚠️ 29 warnings (standard input validation warnings)

## Configuration

Updated `Clarinet.toml` with both contract registrations:
```toml
[contracts.weather-oracle-integration]
path = "contracts/weather-oracle-integration.clar"

[contracts.automated-claim-processing]
path = "contracts/automated-claim-processing.clar"
```

## Usage Example

### Creating an Insurance Policy
```clarity
(contract-call? .automated-claim-processing create-policy
  u1                    ;; location-id
  u1000000              ;; coverage: 1 STX
  u100000               ;; premium: 0.1 STX
  "drought"             ;; trigger type
  u50                   ;; threshold: 50mm
  u4320)                ;; duration: ~30 days
```

### Submitting Weather Data
```clarity
(contract-call? .weather-oracle-integration submit-weather-data
  u1                    ;; location-id
  u20260211             ;; date
  u35                   ;; rainfall: 35mm
  u280                  ;; temperature: 28°C
  u65)                  ;; humidity: 65%
```

### Filing a Claim
```clarity
(contract-call? .automated-claim-processing file-claim
  u1                    ;; policy-id
  u35)                  ;; trigger-data (rainfall below threshold)
```

## Future Enhancements

- Integration with external weather oracle APIs
- Multi-sig admin controls for critical operations
- Policy renewal mechanisms
- Partial payout support for graduated severity
- Mobile app integration for policy management
- Additional parametric triggers (temperature, wind, etc.)

## Documentation

Comprehensive project documentation is available in `README.md` covering:
- System architecture
- Use cases and benefits
- Getting started guide
- Deployment instructions
- Security considerations

## Deployment Readiness

- ✅ Contracts syntactically valid
- ✅ No compilation errors
- ✅ Clean code structure
- ✅ Comprehensive inline documentation
- ✅ Test files scaffolded
- ⚠️ Requires security audit before mainnet
- ⚠️ Needs integration testing with real oracle data
