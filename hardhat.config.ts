import hardhatToolboxViemPlugin from "@nomicfoundation/hardhat-toolbox-viem";
import { configVariable, defineConfig } from "hardhat/config";

// Opsional: SOLC_PATH menunjuk compiler lokal (mis. soljson.js dari paket npm `solc`)
// bila binaries.soliditylang.org tidak dapat diakses. Tanpa SOLC_PATH, Hardhat
// mengunduh compiler seperti biasa.
const solcPath = process.env.SOLC_PATH;

export default defineConfig({
  plugins: [hardhatToolboxViemPlugin],
  solidity: {
    profiles: {
      default: {
        version: "0.8.39",
        ...(solcPath ? { path: solcPath } : {}),
      },
      production: {
        version: "0.8.39",
        ...(solcPath ? { path: solcPath } : {}),
        settings: {
          optimizer: {
            enabled: true,
            runs: 200,
          },
        },
      },
    },
  },
  networks: {
    hardhatMainnet: {
      type: "edr-simulated",
      chainType: "l1",
    },
    hardhatOp: {
      type: "edr-simulated",
      chainType: "op",
    },
    sepolia: {
      type: "http",
      chainType: "l1",
      url: configVariable("SEPOLIA_RPC_URL"),
      accounts: [configVariable("SEPOLIA_PRIVATE_KEY")],
    },
  },
});
