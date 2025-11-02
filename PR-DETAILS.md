## Summary

This pull request introduces smart contracts for plant health management using DevOps principles on the Stacks blockchain. The system treats houseplant care as a distributed system problem, implementing observability metrics and controlled deployment strategies for irrigation.

## Changes

### New Contracts

#### 1. `leaf-health-observability.clar` (341 lines)

A comprehensive health monitoring system for plants with:

- **Plant Registry**: Register and manage multiple plants with unique identifiers
- **Health Metrics**: Track health scores, color indices, vitality, and leaf counts
- **Observer Authorization**: Role-based access control for data collection
- **SLO Management**: Define and track Service Level Objectives for plant health
- **Alerting System**: Automatic alerts when health metrics fall below thresholds
- **Historical Tracking**: Time-series data for trend analysis and diagnostics

**Key Functions:**
- `register-plant`: Add new plants to the monitoring system
- `record-observation`: Submit health measurements from observers
- `create-slo`: Define health objectives and targets
- `create-alert`: Generate alerts for degraded health conditions
- `acknowledge-alert`: Mark alerts as reviewed

#### 2. `irrigation-rollout-controller.clar` (421 lines)

An irrigation deployment system with canary releases and auto-rollback:

- **Zone Management**: Create and manage irrigation zones with multiple plants
- **Deployment Strategies**: Support for canary, blue-green, and progressive rollout patterns
- **Progressive Delivery**: Gradually increase irrigation levels across steps
- **Health Monitoring**: Track plant response to irrigation changes
- **Auto-Rollback**: Automatically revert changes if plant health degrades
- **Safety Controls**: Global safety mode to halt all deployments during emergencies

**Key Functions:**
- `create-zone`: Initialize irrigation zones with plant counts
- `start-deployment`: Begin controlled irrigation change with strategy selection
- `advance-deployment`: Progress through deployment steps
- `record-canary-result`: Submit health measurements for canary validation
- `trigger-rollback`: Manual or automatic rollback to previous state
- `snapshot-zone-health`: Record zone-wide health metrics

### Technical Details

**Constants & Error Handling:**
- Defined health score ranges (0-100)
- Irrigation level limits (0-1000ml per day)
- Threshold values for warnings (50) and critical alerts (30)
- Comprehensive error codes for validation and authorization

**Data Structures:**
- Plant registry with ownership and metadata
- Observation records with timestamps and metrics
- Deployment history for audit trails
- Canary metrics for health comparison
- Rollback records for debugging and analysis

**Security Features:**
- Contract owner controls for critical operations
- Authorization system for observers and operators
- Input validation on all public functions
- State checks before executing deployments
- Safety mode to prevent dangerous operations

## Use Cases

- **Smart Agriculture**: Automated greenhouse management with blockchain audit trails
- **Urban Gardening**: Remote plant monitoring and care for apartment dwellers
- **Research**: Data-driven botanical studies with immutable records
- **Education**: Teaching DevOps concepts through tangible plant care analogies

## Testing

Both contracts pass `clarinet check` with syntax validation. The contracts are ready for unit testing with the generated test files:

- `tests/leaf-health-observability.test.ts`
- `tests/irrigation-rollout-controller.test.ts`

## Dependencies

- Stacks blockchain
- Clarity language (compatible with current Clarinet version)
- No cross-contract dependencies or trait usage

## Configuration

Updated `Clarinet.toml` with both contract definitions:
- leaf-health-observability
- irrigation-rollout-controller

## Future Enhancements

- Integration with IoT sensors for real-time data collection
- Machine learning predictions for optimal irrigation schedules
- Multi-zone orchestration for complex greenhouse layouts
- Mobile application interface for plant owners
- NFT integration for plant ownership and care history

## Notes

- All timestamps use `stacks-block-height` for blockchain consistency
- String helpers included for basic uint-to-string conversion in alerts
- Observer and operator authorization patterns follow best practices
- Rollback mechanisms ensure safe iteration on irrigation parameters
