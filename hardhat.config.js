import { defineConfig } from "hardhat/config";
import hardhatToolboxMochaEthers from "@nomicfoundation/hardhat-toolbox-mocha-ethers";

export default defineConfig({
  plugins: [hardhatToolboxMochaEthers],
  solidity: {
    version: "0.8.26",
    settings: {
      optimizer: {
        enabled: true,
        runs: 200,
      },
      viaIR: true,
    },
  },
  // networks: {
  //   default: {
  //     type: "edr-simulated",
  //     accounts: {
  //       count: 70,
  //     },
  //   },
  //   hardhat: {
  //     type: "edr-simulated",
  //     accounts: {
  //       count: 50,
  //     },
  //   },
  // },
    networks: {
    default: {
      type: "edr-simulated",
      accounts: {
        count: 90,
      },
    },
    hardhat: {
      type: "edr-simulated",
      accounts: {
        count: 50,
      },
    },
  },
});