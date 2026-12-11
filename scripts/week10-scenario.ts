// Menjalankan ulang skenario manual Remix (Panduan Minggu 10, bagian 7)
// pada jaringan simulasi Hardhat. Pelengkap, bukan pengganti, screenshot Remix VM.
// Jalankan: npx hardhat run scripts/week10-scenario.ts
import { network } from "hardhat";
import { BaseError, ContractFunctionRevertedError } from "viem";

const ID_1 = `0x${"11".repeat(32)}` as const;
const ID_2 = `0x${"22".repeat(32)}` as const;
const EVIDENCE = `0x${"aa".repeat(32)}` as const;
const REASON = `0x${"bb".repeat(32)}` as const;
const ZERO = `0x${"00".repeat(32)}` as const;
const STATUS = ["NONE", "SUBMITTED", "APPROVED", "REVOKED"];

const { viem } = await network.create();
const [A, B, C, D] = await viem.getWalletClients();
const label = new Map([
  [A.account.address, "A(admin)"],
  [B.account.address, "B(vendor)"],
  [C.account.address, "C(regulator)"],
  [D.account.address, "D(stranger)"],
]);

const registry = await viem.deployContract("InspectionRegistryV2", [
  A.account.address,
  C.account.address,
]);
const publicClient = await viem.getPublicClient();
console.log("InspectionRegistryV2:", registry.address);

const vendorRole = await registry.read.VENDOR_ROLE();
await registry.write.grantRole([vendorRole, B.account.address], { account: A.account });
console.log("hasRole(VENDOR_ROLE, B) =", await registry.read.hasRole([vendorRole, B.account.address]));

async function show(id: `0x${string}`) {
  const [vendor, evidence, status, updatedAt] = await registry.read.records([id]);
  const reason = await registry.read.revocationReasons([id]);
  return `vendor=${label.get(vendor) ?? vendor} evidence=${evidence.slice(0, 10)}… status=${STATUS[status]} updatedAt=${updatedAt} reason=${reason.slice(0, 10)}…`;
}

function decode(err: unknown) {
  if (err instanceof BaseError) {
    const revert = err.walk((e) => e instanceof ContractFunctionRevertedError);
    if (revert instanceof ContractFunctionRevertedError) {
      return `${revert.data?.errorName}(${(revert.data?.args ?? []).map(String).join(", ")})`;
    }
    return err.shortMessage;
  }
  return String(err);
}

type Step = { n: number; who: typeof A; desc: string; id: `0x${string}`; run: () => Promise<`0x${string}`> };

const steps: Step[] = [
  { n: 1, who: D, desc: "submit ID_1", id: ID_1, run: () => registry.write.submit([ID_1, EVIDENCE], { account: D.account }) },
  { n: 2, who: B, desc: "submit ID_1, EVIDENCE", id: ID_1, run: () => registry.write.submit([ID_1, EVIDENCE], { account: B.account }) },
  { n: 3, who: B, desc: "approve ID_1", id: ID_1, run: () => registry.write.approve([ID_1], { account: B.account }) },
  { n: 4, who: C, desc: "revoke ID_1, REASON (belum APPROVED)", id: ID_1, run: () => registry.write.revoke([ID_1, REASON], { account: C.account }) },
  { n: 5, who: C, desc: "approve ID_1", id: ID_1, run: () => registry.write.approve([ID_1], { account: C.account }) },
  { n: 6, who: C, desc: "revoke ID_1, ZERO", id: ID_1, run: () => registry.write.revoke([ID_1, ZERO], { account: C.account }) },
  { n: 7, who: C, desc: "revoke ID_1, REASON", id: ID_1, run: () => registry.write.revoke([ID_1, REASON], { account: C.account }) },
  { n: 8, who: B, desc: "submit lagi ID_1", id: ID_1, run: () => registry.write.submit([ID_1, EVIDENCE], { account: B.account }) },
  { n: 9, who: A, desc: "revokeRole(VENDOR_ROLE, B)", id: ID_1, run: () => registry.write.revokeRole([vendorRole, B.account.address], { account: A.account }) },
  { n: 10, who: B, desc: "submit ID_2", id: ID_2, run: () => registry.write.submit([ID_2, EVIDENCE], { account: B.account }) },
];

for (const s of steps) {
  const before = await show(s.id);
  let result: string;
  try {
    const hash = await s.run();
    const receipt = await publicClient.waitForTransactionReceipt({ hash });
    const events = await publicClient.getContractEvents({
      address: registry.address,
      abi: registry.abi,
      blockHash: receipt.blockHash,
    });
    result = `SUKSES (status=${receipt.status}, gasUsed=${receipt.gasUsed}) events=[${events.map((e) => e.eventName).join(", ")}]`;
  } catch (err) {
    result = `REVERT ${decode(err)}`;
  }
  const after = await show(s.id);
  console.log(`\nLangkah ${s.n}: ${label.get(s.who.account.address)} ${s.desc}`);
  console.log(`  hasil : ${result}`);
  console.log(`  before: ${before}`);
  console.log(`  after : ${after}`);
}
console.log("\nhasRole(VENDOR_ROLE, B) =", await registry.read.hasRole([vendorRole, B.account.address]));
