# InspectionRegistry

Praktikum Blockchain & Distributed Ledger Technology

| | |
|---|---|
| Nama | Achmad Rafi |
| NIM | 2313000018 |
| URL repo | https://github.com/achmadrafi18-design/inspection-registry |

## Lingkungan dan versi

| Komponen | Versi |
|---|---|
| Node.js | v22.23.5 (minimal 22.13.0) |
| npm | 10.9.9 |
| Hardhat | 3.25.0 (template `node-test-runner-viem`) |
| Solidity | 0.8.39 (kompatibel dengan `pragma ^0.8.24`), profil default tanpa optimizer, profil `production` optimizer 200 run |
| OpenZeppelin Contracts | 5.4.0 (`--save-exact`) |

`hardhat.config.ts` membaca variabel opsional `SOLC_PATH`. Jika diisi, Hardhat memakai compiler lokal (mis. `soljson.js` dari paket npm `solc@0.8.39`) dan tidak mengunduh dari `binaries.soliditylang.org`. Variabel ini hanya dipakai di lingkungan yang memblokir host tersebut. Di laptop saya `SOLC_PATH` tidak diset; Hardhat mengunduh solc 0.8.39 secara otomatis.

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
- Commit baseline: `ad2e6a8` (branch `main`). Hasil: 4 passing.

V1 dan test-nya **tidak diubah** di minggu 10 dan 11.

---

## Minggu ke-10: correctness dan kontrol akses (V2)

Branch: `praktikum/minggu-10` · commit baseline `ad2e6a8` · commit V2 acuan `e12288f` · commit final: `2344090`.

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

### Refleksi

> Asumsi V1 yang berubah adalah bahwa regulator cukup satu alamat tetap. Di V2 siapa yang boleh bertindak menjadi data yang dikelola admin lewat role, sehingga saya harus memikirkan apa yang terjadi pada histori ketika role dicabut. Test yang menangkap bug adalah `testVendorCannotApprove`: saat `onlyRole(REGULATOR_ROLE)` dihapus dari `approve`, test ini gagal dengan pesan `call should revert`, bersama `testUnauthorizedCallLeavesNoContractLogs` dan `testAdminCanReplaceRegulator`. Dari test individual `testRegrantDoesNotRestoreRevokedInspection` saya belajar bahwa memberi kembali role kepada vendor tidak sama dengan memulihkan inspeksi yang sudah REVOKED. Risiko yang belum diatasi: satu address masih boleh memegang role vendor dan regulator sekaligus sehingga self-approval mungkin terjadi, dan hash bukti tidak membuktikan dokumen inspeksinya benar.

### Deklarasi penggunaan AI

| | |
|---|---|
| Alat | Claude (Anthropic) |
| Bagian yang dibantu | Rekonstruksi V1, penyalinan kode acuan V2 dari panduan, 3 test individual, skrip skenario manual, draf README/refleksi |
| Cara verifikasi | Menjalankan ulang `npm ci` dan seluruh Solidity test di WSL laptop sendiri (37 passing); membaca ketiga test individual dan mencocokkannya dengan expected behavior; mengubah author commit menjadi nama sendiri |

---

## Minggu ke-11: automated testing pada InspectionRegistryV2

Branch: `praktikum/minggu-11` · commit baseline: commit terakhir minggu 10 (`2344090`) · commit final: lihat `git log`.
Business contract tetap V2 dan **tidak diubah** (`git diff 2344090 -- contracts/InspectionRegistryV2.sol` kosong).

### File baru

| File | Isi |
|---|---|
| `contracts/InspectionRegistryWeek11.t.sol` | 8 test function acuan: 2 constructor, 1 matrix 12 skenario, event revoke, timestamp sama, urutan guard, 2 fuzz |
| `contracts/InspectionRegistryMockWeek11.t.sol` | 4 test function acuan: consumer `InspectionGateWeek11`, mock, integrasi lokal dengan V2 nyata |
| `contracts/InspectionRegistryWeek11Individual.t.sol` | 2 regression test individual (hasil peer review) |

### Hitungan test (jangan dicampur)

| Hitungan | Jumlah |
|---|---|
| Test function acuan (16 + 8 + 4) | **28** |
| + V1 (4) + individual minggu 10 (3) + individual minggu 11 (2) | **37 passing** total (`bukti/minggu-11/11-final-aman.txt`) |
| Skenario di dalam `testAllTwelveStateOperationPairs` | 12 (3 sah, 9 ditolak) |
| Run per fuzz test (output aktual) | `testFuzzTwoRecordsRemainIndependent(bytes32,bytes32) (runs: 256)`, `testFuzzDuplicateCannotChangeEvidence(bytes32) (runs: 256)` |

Baseline sebelum file baru: 23 passing (`00-baseline.txt`). Setelah dua file acuan ditambahkan: 35 passing (`01-suite-baru.txt`).

Dijalankan ulang di WSL laptop sendiri:

![37 passing di WSL laptop sendiri](bukti/screenshot/ss-37-passing.png)

### Test matrix requirement–actor–state–input–expected–actual

| Requirement | Actor | State awal | Input | Expected | Actual |
|---|---|---|---|---|---|
| submit hanya dari NONE | vendor | NONE / SUBMITTED / APPROVED / REVOKED | ID, EVIDENCE | SUBMITTED / `InvalidStatus(ID,0,1)` / `(ID,0,2)` / `(ID,0,3)` | ✔ (matrix) |
| approve hanya dari SUBMITTED | regulator | NONE / SUBMITTED / APPROVED / REVOKED | ID | `InvalidStatus(ID,1,0)` / APPROVED / `(ID,1,2)` / `(ID,1,3)` | ✔ (matrix) |
| revoke hanya dari APPROVED | regulator | NONE / SUBMITTED / APPROVED / REVOKED | ID, REASON | `InvalidStatus(ID,2,0)` / `(ID,2,1)` / REVOKED / `(ID,2,3)` | ✔ (matrix) |
| call gagal tidak mengubah record | sesuai op | 9 pasangan ilegal | — | snapshot (vendor, evidence, status, time, reason) sama | ✔ (matrix) |
| alamat otoritas valid | deployer | — | admin = 0x0 / regulator = 0x0 | `ZeroAddress()` | ✔ |
| event revoke sesuai storage | regulator | APPROVED | ID, REASON | 2 log: `StatusChanged(2→3)`, `InspectionRevoked(ID, REASON, regulator)`; storage reason = REASON | ✔ |
| timestamp boleh sama | vendor, regulator | NONE | 3 aksi di t=1000 | REVOKED, `updatedAt` = 1000 | ✔ |
| authorization sebelum state | vendor | NONE | approve(ID) | `AccessControlUnauthorizedAccount(vendor, REGULATOR_ROLE)` (bukan `InvalidStatus`) | ✔ |
| record independen | vendor, regulator | dua ID berbeda (fuzz) | approve ID pertama | ID kedua identik | ✔ 256 run |
| ID tidak dapat dipakai ulang | vendor | SUBMITTED | replacement acak (fuzz, termasuk 0x0) | `InvalidStatus(ID,0,1)`; record identik | ✔ 256 run |
| consumer menerima APPROVED | gate | mock APPROVED | ID | `true` | ✔ |
| consumer menolak REVOKED | gate | mock REVOKED | ID | `NotApproved(ID, REVOKED)` | ✔ |
| kegagalan dependency diteruskan | gate | mock broken | ID | `DependencyUnavailable()` | ✔ |
| integrasi lokal 2 kontrak | gate + V2 nyata | APPROVED → REVOKED | ID | `true`, lalu `NotApproved(ID, REVOKED)` | ✔ |
| *Individual:* hanya regulator boleh revoke | vendor, stranger | APPROVED | ID, REASON valid | `AccessControlUnauthorizedAccount(caller, REGULATOR_ROLE)`; 0 log; record + reason identik | ✔ |
| *Individual:* event submit sesuai storage | vendor | NONE | ID, EVIDENCE | `InspectionSubmitted(ID, vendor, EVIDENCE)` + `StatusChanged(0→1, vendor)`; evidence log = storage | ✔ |

### Fuzz: batas domain

- `testFuzzTwoRecordsRemainIndependent` menormalkan input agar nonzero dan berbeda, jadi test ini **tidak** menguji zero ID atau duplicate. Kasus itu tetap ditangani `testEmptyIdReverts` dan `testDuplicateCannotOverwriteRecord`.
- `testFuzzDuplicateCannotChangeEvidence` sengaja menerima replacement 0x0. Karena `atStatus` berjalan sebelum validasi evidence, error yang diharapkan tetap `InvalidStatus`.
- Keduanya menguji property pada satu alur tetap. Ini bukan stateful invariant testing atas urutan acak grant/revoke/submit/approve, dan bukan bukti formal.

### Coverage

Perintah: `npx hardhat test solidity --coverage` (flag bawaan Hardhat 3, tanpa plugin `solidity-coverage`). Bukti: `bukti/minggu-11/12-coverage-final.txt`, `coverage-index.png`, `coverage-InspectionRegistryV2.png`.

| File | Line % | Statement % (tabel terminal) | Uncovered |
|---|---|---|---|
| `contracts/InspectionRegistry.sol` (V1) | 73.91 | 66.67 | 49, 56-60 |
| `contracts/InspectionRegistryV2.sol` | **100.00** (28/28) | **100.00** | – |
| Total | 88.24 | 85.42 | |

- **Branch coverage: tidak tersedia.** `lcov.info` tidak berisi data branch (tidak ada baris `BRDA`). Halaman HTML menulis "Branches 100% 0/0" dan "Functions 100% 0/0", tetapi `0/0` artinya tidak diukur, bukan 100%.
- **Denominator:** laporan hanya mencakup source non-test di `contracts/` (V1 dan V2). Test contract (`*.t.sol`) dan mock/consumer di dalamnya tidak dihitung, begitu pula library OpenZeppelin. Angka Total menggabungkan V1 dan V2, jadi jangan dibandingkan langsung dengan angka V2 saja. Kolom "Statements" di HTML (45/51 = 88,23%) mengikuti hitungan baris, berbeda dari kolom Statement % di tabel terminal (85,42%).
- V1 tidak 100% karena test minggu 9 tidak pernah memanggil `revoke` V1 (baris 56-60) dan tidak menguji `approve` dari state yang salah (baris 49).
- **Baris tereksekusi dan assertion yang memeriksanya:** `revocationReasons[id] = reasonHash;` di `revoke` diperiksa oleh `require(registry.revocationReasons(ID) == REASON, "wrong stored reason")` di `testRevokeAuditEventAndReason` (juga `testHappyPathThroughRevoke`).
- **Behavior yang belum dijamin meski coverage 100%:** sebelum test individual, baris `emit InspectionSubmitted(...)` dan modifier `onlyRole` di `revoke` sudah tereksekusi (coverage 100%), tetapi mutasi M3/M4 di bawah tetap lolos dari 35 test. Coverage hanya menunjukkan baris dijalankan, bukan bahwa hasilnya diperiksa.

Coverage di laptop sendiri:

![Coverage di laptop sendiri](bukti/screenshot/ss-coverage.png)

### Mutation check

| Eksperimen | Kode berubah | Test yang mendeteksi | Mengapa gagal | Setelah dipulihkan |
|---|---|---|---|---|
| M1 | `approve`: `onlyRole(REGULATOR_ROLE)` dihapus | `testVendorCannotApprove`, `testUnauthorizedCallLeavesNoContractLogs`, `testAdminCanReplaceRegulator` (`call should revert`) dan `testUnauthorizedBeforeStateValidation` (`wrong error`). 31 passing, 4 failing | Tiga test pertama membuktikan **akses terlarang benar-benar berhasil** (vendor/regulator lama bisa approve). Test keempat hanya mendeteksi **perubahan urutan error**: ID belum ada, jadi error berubah menjadi `InvalidStatus`, bukan karena approve berhasil | 35 passing |
| M2 | `revoke`: `emit InspectionRevoked(...)` dikomentari | hanya `testRevokeAuditEventAndReason` (`expected two revoke logs`). 34 passing, 1 failing | Bukti audit hilang padahal state dan reason storage tetap benar. 16 test minggu 10 tetap lulus karena tidak ada yang memeriksa event ini | 35 passing |

Bukti: `bukti/minggu-11/03` s.d. `06`. Mutasi hanya sementara. Kontrak yang di-commit adalah versi aman.

**Diulang sendiri di laptop: mutasi M3 (`onlyRole(REGULATOR_ROLE)` dihapus dari `revoke`).**
Baris `external onlyRole(REGULATOR_ROLE) atStatus(id, Status.APPROVED)` diubah menjadi `external atStatus(id, Status.APPROVED)`. Hasilnya 36 passing, 1 failing: hanya `testVendorAndStrangerCannotRevokeApproved` yang gagal (`non-regulator revoked`). Setelah dipulihkan dengan `git checkout -- contracts/InspectionRegistryV2.sol`, hasil kembali 37 passing.

![Mutasi M3: 36 passing, 1 failing](bukti/screenshot/ss-mutasi-gagal.png)

![Setelah dipulihkan: 37 passing](bukti/screenshot/ss-mutasi-pulih.png)

Catatan: pada percobaan pertama kata `external` ikut terhapus sehingga muncul `Error HHE910: Compilation failed`. Itu bukan mutasi yang valid, karena kontrak tidak terkompilasi dan test tidak berjalan sama sekali. Mutasi yang benar harus tetap lolos compile supaya yang diuji adalah kekuatan test, bukan sintaks.

### Peer review dan regression test individual

> **Isi nama reviewer dan lakukan pertukaran dengan pasanganmu sendiri.** Temuan di bawah ini nyata dan bisa diulang: dua mutasi lolos dari seluruh suite.

| | |
|---|---|
| Reviewer | Ferdian Dwi Ditama (2313000004) |
| Temuan 1 | Tidak ada test yang memanggil `revoke` dengan caller tanpa `REGULATOR_ROLE`. Mutasi M3 (hapus `onlyRole` dari `revoke`) → **35 passing, 0 failing** (`07-M3-...SEBELUM-test-individual.txt`) |
| Temuan 2 | Tidak ada test yang memeriksa log dari `submit`. Mutasi M4 (`InspectionSubmitted` mencatat evidence 0x0) → **35 passing, 0 failing** (`08-M4-...SEBELUM-test-individual.txt`) |
| Respons | Menulis test lebih dulu, membuktikan test gagal pada mutasi, memulihkan kode, lalu menyimpan test sebagai regression protection. Kode produksi V2 sudah benar, jadi tidak ada perubahan produksi |
| Test tambahan | `testVendorAndStrangerCannotRevokeApproved` → gagal pada M3 (`non-regulator revoked`, 36/1). `testSubmitEmitsExactInspectionSubmittedEvent` → gagal pada M4 (`wrong logged evidence`, 36/1). Bukti: `09-`, `10-` |

**Perbedaan dari test yang sudah ada:** `testVendorCannotApprove` hanya menguji role pada `approve`; matrix minggu 11 selalu memakai regulator untuk `revoke`. `testApprovalEmitsExactAuditEvent` dan `testRevokeAuditEventAndReason` hanya merekam log `approve`/`revoke`, sedangkan test baru memeriksa log `submit`. Test revoke baru menyiapkan state APPROVED dan reason valid agar kegagalan hanya bisa berasal dari guard role.

### Keterbatasan mock dan fuzz

Mock yang lulus tidak membuktikan oracle/registry nyata benar, RPC selalu tersedia, atau frontend sudah terintegrasi. `testGateAgainstRealRegistry` adalah integrasi lokal dua kontrak, bukan end-to-end DApp. Fuzz memakai alur tetap (lihat batas domain di atas).

### Refleksi

> Hal yang tidak terdeteksi suite minggu 10 adalah hilangnya event `InspectionRevoked`: ketika M2 mengomentari emit tersebut, ke-16 test lama tetap hijau dan hanya `testRevokeAuditEventAndReason` yang gagal. Jadi state akhir yang benar belum menjamin jejak auditnya benar. Keterbatasan mock: `RegistryReadMockWeek11` hanya mengembalikan status yang ditentukan sendiri, sehingga tidak membuktikan perilaku registry atau jaringan nyata; fuzz `testFuzzTwoRecordsRemainIndependent` juga menormalkan input sehingga zero ID tidak diuji di sana. Test individual paling penting bagi saya adalah `testVendorAndStrangerCannotRevokeApproved`. Saat saya sendiri menghapus `onlyRole(REGULATOR_ROLE)` dari `revoke`, hanya test ini yang gagal, padahal coverage V2 sudah 100%. Saya juga belajar bahwa mutasi harus tetap lolos compile; percobaan pertama saya gagal compile karena `external` ikut terhapus.

### Deklarasi penggunaan AI (minggu 11)

| | |
|---|---|
| Alat | Claude (Anthropic) |
| Bagian yang dibantu | Penyalinan 12 test acuan dari panduan, eksperimen mutasi M1–M4, 2 regression test individual, screenshot coverage, draf README/refleksi |
| Cara verifikasi | Menjalankan 37 test dan coverage di WSL laptop sendiri; mengulang mutasi M3 sendiri (hapus `onlyRole(REGULATOR_ROLE)` dari `revoke` → 36 passing, 1 failing → dipulihkan → 37 passing); membaca dan memahami kedua regression test individual |
