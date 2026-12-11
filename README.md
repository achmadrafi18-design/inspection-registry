# InspectionRegistry

Praktikum Blockchain & Distributed Ledger Technology

| | |
|---|---|
| Nama | **(isi nama)** |
| NIM | **(isi NIM)** |
| URL repo | **(isi URL repo)** |

> Hash commit di bawah adalah hash di repo yang saya buat. Setelah kamu push atau commit ulang di laptopmu, ganti dengan hash milikmu (`git log --oneline`).

## Lingkungan dan versi

| Komponen | Versi |
|---|---|
| Node.js | v22.23.5 (minimal 22.13.0) |
| npm | 10.9.9 |
| Hardhat | 3.25.0 (template `node-test-runner-viem`) |
| Solidity | 0.8.39 (kompatibel dengan `pragma ^0.8.24`), profil default tanpa optimizer, profil `production` optimizer 200 run |
| OpenZeppelin Contracts | 5.4.0 (`--save-exact`) |

`hardhat.config.ts` membaca variabel opsional `SOLC_PATH`. Jika diisi, Hardhat memakai compiler lokal (mis. `soljson.js` dari paket npm `solc@0.8.39`) dan tidak mengunduh dari `binaries.soliditylang.org`. Variabel ini hanya dipakai di lingkungan yang memblokir host tersebut. Di laptop biasa, biarkan kosong.

## Perintah reproduksi

```bash
npm ci
npx hardhat compile
npx hardhat test solidity     # semua Solidity test
npx hardhat test              # semua test (Solidity + node:test)
npx hardhat run scripts/week10-scenario.ts   # skenario manual 10 langkah (opsional)
```

---

## Minggu ke-9: V1 (baseline)

- `contracts/InspectionRegistry.sol`: satu regulator `immutable`, semua address boleh `submit`, error `Unauthorized()`/`InvalidStatus()` tanpa konteks, `revoke(id)` tanpa alasan.
- `contracts/InspectionRegistry.t.sol`: 4 test dasar (submit, regulator approve, non-regulator ditolak, duplicate ditolak).
- Commit baseline: `4c2155c` (branch `main`). Hasil: 4 passing.

V1 dan test-nya **tidak diubah** di minggu 10 dan 11.

---

## Minggu ke-10: correctness dan kontrol akses (V2)

Branch: `praktikum/minggu-10` · commit baseline `4c2155c` · commit V2 acuan `dc1e7ad` · commit final: lihat `git log`.

### Ringkasan perubahan V1 → V2

| Aspek | V1 | V2 |
|---|---|---|
| Otoritas | `address immutable regulator` | OpenZeppelin `AccessControl`: `DEFAULT_ADMIN_ROLE`, `VENDOR_ROLE`, `REGULATOR_ROLE` |
| Submit | semua address | hanya `VENDOR_ROLE` |
| Guard state | `if` berulang di tiap fungsi | modifier `atStatus(id, expected)` |
| Error | `Unauthorized()`, `InvalidStatus()` | `AccessControlUnauthorizedAccount(address,bytes32)`, `InvalidStatus(id, expected, actual)`, `ZeroAddress`, `EmptyId`, `EmptyEvidence`, `EmptyReason` |
| Event status | `StatusChanged(id, status)` | `StatusChanged(id, from, to, actor)` + `InspectionRevoked(id, reasonHash, actor)` |
| Pencabutan | `revoke(id)` | `revoke(id, reasonHash)`; alasan tidak boleh kosong, disimpan di `revocationReasons` |

**ABI yang berubah:** constructor `(address)` → `(address admin_, address regulator_)`; `revoke(bytes32)` → `revoke(bytes32,bytes32)`; signature event `StatusChanged` berubah (topic0 berbeda); ada event baru `InspectionRevoked` dan fungsi-fungsi `AccessControl` (`grantRole`, `revokeRole`, `hasRole`, `renounceRole`, `getRoleAdmin`); getter `regulator()` hilang. V2 adalah deployment baru, bukan upgrade proxy. Data V1 tidak ikut pindah.

### Role matrix

| Role | Hak bisnis | Hak pengelolaan |
|---|---|---|
| `DEFAULT_ADMIN_ROLE` | tidak otomatis boleh submit/approve/revoke | `grantRole`/`revokeRole` semua role |
| `VENDOR_ROLE` | `submit` record baru | tidak bisa memberi role |
| `REGULATOR_ROLE` | `approve` (SUBMITTED), `revoke` (APPROVED) | tidak bisa memberi role |
| tanpa role | membaca getter publik | tidak bisa mengubah record/role |

### State transition

| State awal | Aksi | Caller | State akhir |
|---|---|---|---|
| NONE | `submit(id, evidenceHash)` | vendor | SUBMITTED |
| SUBMITTED | `approve(id)` | regulator | APPROVED |
| APPROVED | `revoke(id, reasonHash)` | regulator | REVOKED |
| lainnya | — | — | revert `InvalidStatus(id, expected, actual)` |

Urutan guard: `onlyRole` → `atStatus` → validasi input di body.

### Hasil test

`npx hardhat test solidity` → **23 passing** (4 V1 + 16 acuan V2 + 3 individual). Bukti: `bukti/minggu-10/04-final-dengan-individual.txt`.

| Test | State awal | Actor | Aksi | Expected | Actual |
|---|---|---|---|---|---|
| SubmitStoresRecord | NONE | vendor | `submit(ID, EVIDENCE)` | SUBMITTED, field + timestamp 1000 benar | ✔ lulus |
| HappyPathThroughRevoke | NONE | vendor → regulator | submit, approve, revoke | REVOKED, evidence tetap, reason tersimpan | ✔ lulus |
| UnregisteredVendorCannotSubmit | NONE | stranger | `submit` | `AccessControlUnauthorizedAccount(stranger, VENDOR_ROLE)`; record tetap | ✔ lulus |
| VendorCannotApprove | SUBMITTED | vendor | `approve(ID)` | `AccessControlUnauthorizedAccount(vendor, REGULATOR_ROLE)`; record tetap | ✔ lulus |
| ApproveUnknownRevertsWithExactError | NONE | regulator | `approve(ID)` | `InvalidStatus(ID, SUBMITTED, NONE)` | ✔ lulus |
| DuplicateCannotOverwriteRecord | SUBMITTED | vendor | `submit(ID, replacement)` | `InvalidStatus(ID, NONE, SUBMITTED)`; record tetap | ✔ lulus |
| EmptyIdReverts | NONE | vendor | `submit(0x0, EVIDENCE)` | `EmptyId()` | ✔ lulus |
| EmptyEvidenceReverts | NONE | vendor | `submit(ID, 0x0)` | `EmptyEvidence()` | ✔ lulus |
| RevokeBeforeApprovalReverts | SUBMITTED | regulator | `revoke(ID, REASON)` | `InvalidStatus(ID, APPROVED, SUBMITTED)` | ✔ lulus |
| EmptyReasonLeavesApprovedRecordUnchanged | APPROVED | regulator | `revoke(ID, 0x0)` | `EmptyReason()`; record dan reason tetap | ✔ lulus |
| RevokedRecordCannotBeApprovedAgain | REVOKED | regulator | `approve(ID)` | `InvalidStatus(ID, SUBMITTED, REVOKED)` | ✔ lulus |
| VendorCannotGrantItselfRegulatorRole | — | vendor | `grantRole(REGULATOR_ROLE, vendor)` | `AccessControlUnauthorizedAccount(vendor, 0x00)`; tidak ada eskalasi | ✔ lulus |
| RevokedVendorCannotSubmitNewRecord | SUBMITTED | vendor (role dicabut) | `submit(LIFT-02)` | unauthorized; histori ID tetap | ✔ lulus |
| AdminCanReplaceRegulator | SUBMITTED | regulator lama / baru | `approve(ID)` | lama ditolak, baru berhasil → APPROVED | ✔ lulus |
| ApprovalEmitsExactAuditEvent | SUBMITTED | regulator | `approve(ID)` | 1 log, emitter, topic0/1/2, from=1 to=2, APPROVED | ✔ lulus |
| UnauthorizedCallLeavesNoContractLogs | SUBMITTED | vendor | `approve(ID)` | unauthorized, 0 log | ✔ lulus |
| *Individual:* RegrantedVendorCanSubmitNewIdWithoutTouchingHistory | SUBMITTED (ID) | admin, vendor | revokeRole → submit ID_2 gagal → grantRole → submit ID_2 | gagal lalu berhasil; record ID identik | ✔ lulus |
| *Individual:* NonAdminCannotRegrantVendorRole | role dicabut | vendor, regulator | `grantRole(VENDOR_ROLE, vendor)` | `AccessControlUnauthorizedAccount(caller, 0x00)`; `hasRole` tetap false | ✔ lulus |
| *Individual:* RegrantDoesNotRestoreRevokedInspection | REVOKED | admin, vendor | revokeRole + grantRole → submit ID sama | `InvalidStatus(ID, NONE, REVOKED)`; record tetap | ✔ lulus |

### Bukti failure tidak mengubah record

1. **Otomatis:** `testVendorCannotApprove` mengambil `_snapshot(ID)` (hash dari vendor, evidence, status, updatedAt), lalu memajukan waktu ke 2000 sebelum call yang ditolak. Snapshot sesudahnya identik. Seandainya call ditolak tetapi `updatedAt` sempat ditulis, test ini akan gagal.
2. **Manual (pengganti tabel Remix):** `bukti/minggu-10/05-skenario-manual-10-langkah.txt`, langkah 3:
   ```
   Langkah 3: B(vendor) approve ID_1
     hasil : REVERT AccessControlUnauthorizedAccount(0x7099…79C8, 0x20b5…19e6)
     before: vendor=0x7099…79C8 evidence=0xaaaaaaaa… status=SUBMITTED updatedAt=1796997667
     after : vendor=0x7099…79C8 evidence=0xaaaaaaaa… status=SUBMITTED updatedAt=1796997667
   ```
   Kesepuluh langkah sesuai expected result di panduan. Catatan: viem menolak call yang revert saat estimasi gas, jadi transaksi yang ditolak tidak masuk blok. Receipt dan log on-chain hanya ada untuk langkah yang sukses.

### Mutation check

| Langkah | Isi |
|---|---|
| Kontrol dihapus | `approve`: `external onlyRole(REGULATOR_ROLE) atStatus(id, Status.SUBMITTED)` → `external atStatus(id, Status.SUBMITTED)` |
| Test gagal | `testVendorCannotApprove`, `testUnauthorizedCallLeavesNoContractLogs`, `testAdminCanReplaceRegulator` (17 passing, 3 failing). Pesan: `call should revert`, karena vendor atau regulator lama kini berhasil approve |
| Kontrol dipulihkan | file dikembalikan; `git diff` kosong |
| Test lulus | 20 passing |

Bukti: `bukti/minggu-10/02-mutation-onlyRole-approve.txt`, `03-setelah-pulih.txt`. Kode yang di-commit hanya versi aman.

### Perubahan individual: Pilihan C (pemulihan hak vendor)

File: `contracts/InspectionRegistryV2Individual.t.sol` (3 test baru, bukan salinan suite acuan).

**Expected behavior (ditetapkan sebelum coding):** vendor yang role-nya dicabut tidak bisa submit. Setelah admin memberi role lagi, vendor bisa submit ID **baru**. Record lama tetap identik. Hanya admin yang boleh memberi kembali role. Memulihkan role tidak mengubah inspeksi yang sudah REVOKED.

**Alasan desain:** role adalah hak aksi ke depan (siapa yang boleh memanggil fungsi), sedangkan status inspeksi adalah fakta historis per record. Karena itu regrant role tidak boleh "menghidupkan" kembali inspeksi REVOKED dan tidak membuka jalan untuk submit ulang ID yang sama (`InvalidStatus(ID, NONE, REVOKED)`). Kalau bisnis ingin inspeksi ulang, perlu fitur resubmission atau versi record tersendiri, bukan dengan memulihkan role.

### Analisis CEI

V2 tidak melakukan external call di fungsi bisnis. Urutannya check (role, status, input) → effect (storage) → emit event, dan emit bukan interaction.

*Jika notify contract dipanggil sebelum status berubah menjadi APPROVED, lalu memanggil balik `approve`:*
- **Caller** pada call balik adalah alamat notify contract, bukan regulator. `onlyRole(REGULATOR_ROLE)` menolaknya dengan `AccessControlUnauthorizedAccount(notify, REGULATOR_ROLE)`, kecuali admin pernah memberi notify contract role regulator.
- **Status yang terlihat** saat itu masih `SUBMITTED` karena effect belum terjadi. Jadi `atStatus` akan lolos kalau guard role terlewati.
- **Guard yang sudah ada:** `onlyRole` mencegah reentrancy oleh contract tanpa role. Dalam kondisi ini serangan tidak otomatis berhasil.
- **Risiko residual:** (1) jika notify contract diberi `REGULATOR_ROLE` (mis. untuk otomasi), approval bisa dieksekusi dua kali dan menghasilkan dua event `StatusChanged(1→2)` untuk satu record, sehingga audit trail ganda; (2) read-only reentrancy: notify contract atau pihak yang dipanggilnya membaca `records(id)` yang masih SUBMITTED (state basi); (3) notify contract yang revert bisa memblokir seluruh approval (DoS). Mitigasi: ubah state dulu baru panggil eksternal (CEI), tambahkan `ReentrancyGuard` jika perlu, dan jangan memberi role ke contract notifikasi.

### Keterbatasan

Hash bukti hanya membuktikan kecocokan byte terhadap commitment, bukan kualitas inspeksi. `updatedAt` adalah timestamp blok, bukan waktu inspeksi. Satu address boleh memegang role vendor dan regulator sekaligus (V2 tidak melarang self-approval), dan `AccessControl` tidak menjamin pemisahan manusia atau organisasi.

### Refleksi (DRAF, tulis ulang dengan kata-katamu sendiri, 100–150 kata)

> Asumsi V1 yang berubah adalah bahwa "regulator" cukup satu alamat tetap. Di V2, siapa yang boleh bertindak menjadi data yang bisa diubah admin, sehingga muncul pertanyaan baru: apa yang terjadi pada histori saat role dicabut. Test yang paling meyakinkan adalah `testVendorCannotApprove`: saat mutation check menghapus `onlyRole(REGULATOR_ROLE)` dari `approve`, test ini langsung gagal dengan pesan `call should revert`, bersama `testUnauthorizedCallLeavesNoContractLogs` dan `testAdminCanReplaceRegulator`. Dari test individual `testRegrantDoesNotRestoreRevokedInspection` saya belajar bahwa memulihkan role berbeda dengan memulihkan status inspeksi. Risiko yang belum diatasi: satu address boleh memegang role vendor dan regulator sekaligus sehingga self-approval masih mungkin, dan hash bukti tidak membuktikan dokumen aslinya benar.

### Deklarasi penggunaan AI

| | |
|---|---|
| Alat | Claude (Anthropic) |
| Bagian yang dibantu | Rekonstruksi V1, penyalinan kode acuan V2 dari panduan, 3 test individual, skrip skenario manual, draf README/refleksi |
| Cara verifikasi | **(isi sendiri, mis.)** menjalankan `npx hardhat test solidity` di WSL sendiri, membaca setiap test individual, mengulang mutation check, mencoba skenario Remix VM sendiri |
