# Distributed Computing Marketplace

A decentralized marketplace built on Stacks blockchain for renting unused computational power, enabling users to monetize idle computing resources while providing affordable computing solutions to those who need them.

## Overview

The Distributed Computing Marketplace consists of two main smart contracts that work together to create a peer-to-peer computing resource sharing platform:

### Core Components

1. **Marketplace Core Contract** (`marketplace-core.clar`)
   - Manages the main marketplace functionality
   - Handles job postings and matching
   - Manages payments and escrow
   - Tracks reputation and ratings

2. **Compute Node Contract** (`compute-node.clar`)
   - Manages compute node registrations
   - Handles resource specifications and availability
   - Tracks node performance metrics
   - Manages node rewards and penalties

## Key Features

### For Resource Providers (Node Operators)
- **Easy Registration**: Register your computing resources with simple specifications
- **Flexible Pricing**: Set your own hourly rates for different resource types
- **Automated Payments**: Receive payments automatically upon job completion
- **Reputation System**: Build trust through successful job completions
- **Resource Monitoring**: Track your node's utilization and earnings

### For Resource Consumers (Job Requesters)
- **Job Posting**: Submit computing jobs with specific resource requirements
- **Price Discovery**: Find the best rates for your computing needs
- **Escrow Protection**: Funds held in escrow until job completion
- **Quality Assurance**: Access to node ratings and performance history
- **Flexible Duration**: Support for both short-term and long-term computing needs

## How It Works

1. **Node Registration**: Compute providers register their resources on the platform
2. **Job Posting**: Consumers post computing jobs with requirements and budget
3. **Matching**: The system matches jobs with suitable available nodes
4. **Escrow**: Payment is held in escrow until job completion
5. **Execution**: The matched node executes the computing job
6. **Completion**: Upon successful completion, payment is released to the node operator
7. **Rating**: Both parties can rate each other to build reputation

## Smart Contract Architecture

### Data Structures

- **Jobs**: Store job requirements, budget, duration, and status
- **Nodes**: Store node specifications, availability, and performance metrics
- **Contracts**: Link jobs to nodes with agreed terms
- **Payments**: Track escrow, payments, and fees
- **Ratings**: Store reputation data for both nodes and requesters

### Security Features

- **Escrow System**: Secure payment holding until job completion
- **Reputation Tracking**: Prevents bad actors through rating system
- **Resource Verification**: Ensures nodes meet minimum requirements
- **Dispute Resolution**: Basic dispute handling mechanisms
- **Fee Structure**: Platform fees to maintain network health

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Node.js and npm
- Basic understanding of Clarity smart contracts

### Installation

```bash
# Clone the repository
git clone <repository-url>
cd distributed-computing-marketplace

# Install dependencies
npm install

# Check contracts
clarinet check

# Run tests
npm test
```

### Development

```bash
# Create a new contract
clarinet contract new <contract-name>

# Check contract syntax
clarinet check

# Run clarinet console for interactive testing
clarinet console
```

## Contract Functions

### Marketplace Core
- `post-job`: Post a new computing job
- `accept-job`: Accept and start a job
- `complete-job`: Mark job as completed
- `cancel-job`: Cancel a pending job
- `rate-node`: Rate a compute node
- `get-job-details`: Retrieve job information

### Compute Node
- `register-node`: Register a new compute node
- `update-availability`: Update node availability
- `update-specs`: Update node specifications
- `withdraw-earnings`: Withdraw accumulated earnings
- `get-node-info`: Retrieve node information

## Testing

The project includes comprehensive tests for both contracts:

```bash
# Run all tests
npm test

# Run specific test file
npm test tests/marketplace-core_test.ts
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests for new functionality
5. Ensure all tests pass
6. Submit a pull request

## License

This project is licensed under the MIT License.

## Support

For questions, issues, or contributions, please open an issue on GitHub or contact the development team.

---

Built with ❤️ using Clarity and Stacks blockchain technology.
