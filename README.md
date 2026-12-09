# dbctl

**[English](#english) | [한국어](#한국어)**

Menu-driven CLI for connecting to and operating many remote databases — **MariaDB / MySQL, PostgreSQL, Oracle** — from a single connection file.
Two implementations with the same config format and features: **bash** (Linux · macOS · WSL) and **PowerShell** (Windows PowerShell 5.1 · PowerShell 7).

여러 대의 원격 DB(**MariaDB / MySQL, PostgreSQL, Oracle**)를 접속 정보 파일 하나로 관리하며 접속·점검·일괄 실행·모니터링·백업까지 하는 메뉴형 CLI 도구입니다.
**bash**(Linux · macOS · WSL)와 **PowerShell**(Windows PowerShell 5.1 · PowerShell 7) 두 가지 버전이 같은 설정 형식과 기능으로 동작합니다.

```
============================================================
  dbctl v4.1.0  Main Menu
============================================================
  conf: ~/.config/dbctl/db.conf

    1) DB Connect
    2) Search (검색 / 빠른 접속)
    3) Recent (최근 접속)
    4) Health Check (연결 상태 점검)
    5) SQL Run (SQL 일괄 실행)
    6) Monitor (모니터링 스냅샷)
    7) Backup (덤프 백업)

   99) Settings
    0) Exit
```

---

<a id="english"></a>
## English

### Features

| Menu | What it does |
|---|---|
| **1) DB Connect** | Pick a folder → pick a connection → opens the native client (`mariadb`/`mysql`, `psql`, `sqlplus`). With the **query panel**, the screen splits and a list of frequently used queries for that engine appears on the right (tmux / Windows Terminal) |
| **2) Search** | Keyword search across name / folder / host / DB / engine, or fuzzy search with `fzf` |
| **3) Recent** | Recently used connections |
| **4) Health Check** | TCP → login → version check, in parallel. With a single target, also shows server details (read-only / replica role, uptime, sessions…). CSV export |
| **5) SQL Run** | Run the same SQL (typed in, or a `.sql` file picked with `fzf`) on one / a folder / search results / all connections. Read-only SQL runs in parallel; SQL that may modify data runs one by one after a `yes` confirmation and stops at the first failure |
| **6) Monitor** | Snapshot presets per engine: active sessions, long queries, lock waits, transactions, sizes, replication, key status/parameters. Add your own `.sql` presets |
| **7) Backup** | `mariadb-dump`/`mysqldump`, `pg_dump`, Oracle DDL extraction / Data Pump (`expdp`). Compression and retention |
| **99) Settings** | Connection file path, fzf, production-DB protection, parallelism/timeouts, backup options, TLS CA file, SQL folder… |

- **Folders**: connections are grouped into folders (categories) for navigation.
- **Production protection**: connections marked `env = prod` (or whose folder matches a pattern such as `prod*`) show a red `[PROD]` tag, require confirmation before connecting, and get a `[PROD]` prompt in the client.
- **Passwords never appear on the command line** (not visible in `ps` / process lists):
  MySQL-family via a temporary option file (`--defaults-extra-file`), PostgreSQL via `PGPASSWORD` passed only to the child process, Oracle via `/nolog` + a temporary `CONNECT` script.
- **CLI mode** for scripts and cron (`dbctl -H`, `dbctl -e "SQL" target`, `dbctl -B target`) with exit codes.
- **Extensible**: one menu = one file under `modules/`; Monitor presets are plain `.sql` files.

### Repository layout

```
dbctl/
├── README.md
├── LICENSE
├── db.conf.sample        sample connection file (shared)
├── sql/                  Monitor presets (shared): mysql/, pg/, ora/
├── queries/              query panel queries (shared, team): mysql/, pg/, ora/
├── bash/                 bash version
│   ├── dbctl.sh          entry point
│   ├── update.sh         update from a zip / tar.gz / folder (no git needed)
│   ├── lib/              common, config, history, connect, ui, qpanel
│   └── modules/          01_connect … 07_backup, 99_settings
└── powershell/           PowerShell version
    ├── dbctl.ps1         entry point
    ├── dbctl.cmd         launcher that works regardless of the execution policy
    ├── install.ps1       installer (PATH, execution policy, sample config)
    ├── update.ps1        update from a zip / tar.gz / folder (no git needed)
    ├── lib/
    └── modules/
```

### Requirements

Install only the clients for the engines you use, and make sure they are on `PATH`.

| | bash version | PowerShell version |
|---|---|---|
| Shell | bash **4.3+** (GNU coreutils or macOS BSD tools) | Windows PowerShell **5.1** (.NET Framework 4.6+) or PowerShell **7.x** |
| MariaDB / MySQL | `mariadb` or `mysql` | `mariadb.exe` or `mysql.exe` |
| PostgreSQL | `psql` | `psql.exe` |
| Oracle | `sqlplus` (Instant Client Basic + SQL\*Plus) or SQLcl `sql` | `sqlplus.exe` or `sql.exe` |
| Backup | `mariadb-dump`/`mysqldump`, `pg_dump`, `expdp` (Instant Client Tools), `gzip` | same `.exe` tools; gzip is built in (.NET) |
| Optional | `fzf` (fuzzy search), `less` (viewer), `zstd`, `curl` or `wget` (CA download), `tmux` (query panel) | `fzf`, `less`, `zstd`, Windows Terminal (query panel) |

Examples:

```bash
# Debian / Ubuntu
sudo apt install mariadb-client postgresql-client fzf
# RHEL / Rocky / Amazon Linux
sudo dnf install mariadb postgresql fzf
# macOS (Homebrew) — macOS ships bash 3.2, so install a newer bash first
brew install bash fzf mariadb libpq          # or mysql-client instead of mariadb
echo 'export PATH="$(brew --prefix libpq)/bin:$PATH"' >> ~/.zshrc   # psql (libpq is keg-only)
```
```powershell
# Windows
winget install junegunn.fzf
# MariaDB: MariaDB MSI → select "Client Programs" only (or MySQL Installer)
# PostgreSQL: installer → select "Command Line Tools" only
# Oracle: Instant Client Basic + SQL*Plus (+ Tools) zip → extract to one folder and add it to PATH
```

Check what is detected: `99) Settings → Check required programs`.

### Installation

#### bash (Linux · macOS · WSL)

```bash
git clone https://github.com/moonn6pence/dbctl.git ~/tools/dbctl
mkdir -p ~/bin
ln -s ~/tools/dbctl/bash/dbctl.sh ~/bin/dbctl           # make sure ~/bin is on PATH

mkdir -p ~/.config/dbctl
cp ~/tools/dbctl/db.conf.sample ~/.config/dbctl/db.conf
chmod 600 ~/.config/dbctl/db.conf
vi ~/.config/dbctl/db.conf

dbctl
```

Update: `git -C ~/tools/dbctl pull`

macOS: works with the BSD tools that ship with macOS (no GNU coreutils needed). Make sure the Homebrew bash comes before `/bin/bash` in `PATH` (`bash --version` should show 4.3 or later); `dbctl` starts with `#!/usr/bin/env bash`.

#### PowerShell (Windows)

```powershell
git clone https://github.com/moonn6pence/dbctl.git C:\tools\dbctl
# (or "Code → Download ZIP" on GitHub and extract)

powershell -ExecutionPolicy Bypass -File C:\tools\dbctl\powershell\install.ps1
```

`install.ps1` (no admin rights needed):
1. Unblocks downloaded files
2. Offers to set the CurrentUser execution policy to `RemoteSigned` if scripts are blocked
3. Adds `powershell\` to the user `PATH`
4. Creates `%APPDATA%\dbctl\db.conf` from the sample if it does not exist

Open a **new** terminal and run `dbctl`. Edit the connection file with `notepad $env:APPDATA\dbctl\db.conf` (save as **UTF-8**).
If your execution policy cannot be changed (e.g. group policy), use `dbctl.cmd` — it runs the script with `-ExecutionPolicy Bypass` for that run only.

Update: `git -C C:\tools\dbctl pull` (or see the next section if git is not available).

> Use a regular console or Windows Terminal. PowerShell ISE cannot run interactive DB clients.

#### Updating without git (offline / closed networks)

If the target machine cannot reach GitHub, build a zip on a machine that can, carry it in, and run the update script.
Your connection file, settings and history live outside the install folder and are kept.

**1. Build the zip** (any machine with the repository)
```bash
cd ~/tools/dbctl && git pull
git archive --format=zip --prefix=dbctl/ -o ~/dbctl-$(date +%Y%m%d).zip main
```
or download it from GitHub: **Code → Download ZIP**. Line endings follow `.gitattributes` (`.sh` LF, `.ps1` CRLF).

**2. Windows (PowerShell)**
```powershell
update.ps1 C:\transfer\dbctl-20261209.zip          # dbctl's powershell\ folder is on PATH
update.ps1 -Rollback                                 # back to the previous version
```

**3. WSL / Linux (bash)**
```bash
~/tools/dbctl/bash/update.sh /mnt/c/transfer/dbctl-20261209.zip    # zip, tar.gz, or an extracted folder
~/tools/dbctl/bash/update.sh --rollback
```
If WSL uses the Windows install directly (`ln -s /mnt/c/tools/dbctl/bash/dbctl.sh ~/bin/dbctl`), updating on Windows is enough — `update.ps1` also converts the `.sh` files to LF.

What the scripts do: show current → new version and ask; rename the old folder to `<dbctl>.bak.<timestamp>`; put the new version in place; copy back files you added under `sql/` and `modules/` that the new version does not have; unblock files and fix line endings; run `install.ps1` (PowerShell) or create the `~/bin/dbctl` link if missing (bash); keep the 3 newest backups (`-Keep` / `--keep N`, 0 = keep all). They refuse to run on a git clone (use `git pull`). Options: `-Yes`/`-y` (no prompt), `-Dest`/`--dest DIR`, `-NoInstall`.

**First time only** — if the installed version has no update script yet, run the one inside the new zip and point it at your install folder:
```powershell
Expand-Archive C:\transfer\dbctl-20261209.zip C:\transfer\dbctl-new
C:\transfer\dbctl-new\dbctl\powershell\update.ps1 C:\transfer\dbctl-20261209.zip -Dest C:\tools\dbctl
```
```bash
/mnt/c/transfer/dbctl-new/dbctl/bash/update.sh /mnt/c/transfer/dbctl-20261209.zip --dest ~/tools/dbctl
```

### Connection file (`db.conf`)

INI format. Each `[section]` is one connection.

```ini
[prod-order-db]
folder   = production
engine   = mariadb            # mariadb | mysql | postgresql | oracle
endpoint = prod-order.xxxx.ap-northeast-2.rds.amazonaws.com
port     = 3306               # default: 3306 / 5432 / 1521
username = admin
password = secret             # leave empty to be prompted
database = orders

[prod-erp-ora]
folder   = production
engine   = oracle
endpoint = prod-erp.xxxx.rds.amazonaws.com
username = admin
password = secret
database = ORCL               # Oracle service name
schema   = ERP, HR            # schemas to back up (default: login user)
```

| Key | Description |
|---|---|
| `folder` | Folder (category) shown in the menu. Default `default` |
| `engine` | `mariadb`, `mysql`, `postgresql`, `oracle` (aliases such as `aurora-mysql`, `postgres` also work) |
| `endpoint`, `port` | Host and port |
| `username`, `password` | Empty password → asked when connecting; Health Check skips the login test |
| `database` | Database (Oracle: service name) |
| `env` | `prod` / `production` / `prd` / `live` → treated as production. If omitted, the folder name is matched against the production pattern (Settings) |
| `options` | Extra options passed as-is to the client |
| `ssl_ca`, `ssl_verify` | MySQL-family only: per-connection CA file / `on`·`off` (overrides Settings) |
| `sid`, `tns` | Oracle: connect by SID, or by a tnsnames alias / full connect string (`endpoint` optional). Priority: `tns` > `sid` > `database` |
| `schema`, `role` | Oracle: schemas for backup, `role = sysdba` etc. |

Lines starting with `#` or `;` are comments (inline comments are not supported, because passwords may contain `#`).

Connection file lookup order: `-c FILE` option → `DBCTL_CONF` environment variable → path saved in Settings → default path.

### Usage

#### Menu

Run `dbctl` with no arguments. Type a number and press Enter; `0` goes back, `q` quits.
Health Check, SQL Run and Backup first ask for the target: **one connection / a folder / search keyword / all**.

#### Command line

```bash
dbctl                                    # menu
dbctl prod-order-db                      # connect directly (exact name → connect; several matches → choose)
dbctl -l                                 # list connections
dbctl -H                                 # health check all (exit 1 if anything fails)
dbctl -H prod-order-db                   # single DB + server details
dbctl -H staging -o hc.csv               # a folder, save CSV
dbctl -e "SELECT count(*) FROM orders" prod-order-db
dbctl -T -e "SELECT * FROM users" prod-user-pg        # TSV output (Oracle: CSV)
dbctl -f ./check.sql staging             # run a SQL file on a whole folder → summary + result files
dbctl -y -e "UPDATE t SET ..." stg-db    # modifying SQL requires -y
dbctl -B production                      # back up a folder
```

`target` = connection name | `folder/name` | folder name | search keyword | `ALL`

| Option | bash | PowerShell | Description |
|---|---|---|---|
| connection file | `-c FILE` | `-c FILE` / `-Conf` | Use another connection file for this run |
| list | `-l` | `-l` / `-List` | List connections |
| health check | `-H [target]` | `-H` / `-Health` | Health check |
| SQL | `-e "SQL" target` | `-e` / `-Sql` | Run SQL |
| SQL file | `-f FILE target` | `-f` / `-SqlFile` | Run a SQL file |
| backup | `-B target` | `-B` / `-Backup` | Back up |
| output | `-o FILE` (with `-H`) | `-o` / `-Out` (with `-H`, or `-e`/`-f` on one target) | Save result |
| TSV | `-T` | `-T` / `-Tsv` | TSV output for `-e`/`-f` |
| allow writes | `-y` | `-y` / `-Yes` | Allow modifying SQL (INSERT/UPDATE/DDL…) |
| version / help | `-V` / `-h` | `-V` / `-Help` | |

Exit codes: `0` all succeeded, `1` at least one failed, `2` usage error (including modifying SQL without `-y`).

PowerShell notes: switches cannot be combined (`-Ty` ✗ → `-T -y` ✓); `-h` means `-Health`, use `-Help`; use `-o FILE` instead of `>` (Windows PowerShell 5.1 writes UTF-16 with `>`).

cron example (bash):
```cron
0 3 * * *     $HOME/bin/dbctl -B production >> $HOME/dbctl_backup/backup.log 2>&1
*/10 * * * *  $HOME/bin/dbctl -H || echo "DB health check failed" | mail -s dbctl me@example.com
```

### Feature details

**Query panel (DB Connect)**
- When you connect, the screen splits: the client on the left, a list of frequently used queries for that engine on the right (`fzf` search + preview, or a numbered list). Switch panes with the mouse or `Ctrl-b ←/→` (tmux) / `Alt+←/→` (Windows Terminal).
- Pick a query → fill in its placeholders → it is sent to the client on the left as a single line (comments removed):
  - `insert` (default): typed into the client's input line; you press Enter yourself
  - `execute`: typed and executed — **production connections always fall back to insert**
  - `copy`: copied to the clipboard only
  - In the panel you can also press `i` / `x` / `c` per query.
- bash uses **tmux** (outside tmux a private tmux session is started just for the connection; inside tmux the current pane is split). PowerShell uses **Windows Terminal** (`wt split-pane`); the query is put on the clipboard and pasted into the left pane (Ctrl+V via SendKeys).
- `Settings → 27` query panel `auto` (use when available and the terminal is ≥ 120 columns) / `on` / `off`, `28` send mode, `29` panel width (%), `30` query folders. Without tmux / Windows Terminal, or with `off`, DB Connect works exactly as before.
- Query files: shared `queries/<mysql|pg|ora>/` in this repository (managed with git), personal `~/.config/dbctl/queries/<…>/` (`%APPDATA%\dbctl\queries\<…>\`). A personal file with the same name overrides the shared one; editing a shared query in the panel copies it to the personal folder first. Files are sorted by name (`110_…`, `210_…` = category order).
```sql
-- title: Privileges · table privileges granted directly to a user
-- param: user     user to check
-- param: schemas  user schemas (comma separated)
SELECT ...
WHERE grantee.rolname = {{user:str}}
  AND c.relkind IN ({{kinds:list=r,p,v,m,f}})
  AND n.nspname IN ('pg_catalog', 'information_schema', {{schemas:list}})
  AND ... LIMIT {{limit:num=20}};
```
  | Placeholder | Input | Inserted as |
  |---|---|---|
  | `{{name:str}}` | `app_user` | `'app_user'` (quotes escaped) |
  | `{{name:list}}` | `sales, billing` | `'sales', 'billing'` |
  | `{{name:num}}` | `20` | `20` (numbers only) |
  | `{{name}}` / `{{name:raw}}` | `sales.orders` | `sales.orders` (as is: identifiers, keywords) |
  | `{{name=default}}` | Enter | default value |

  The last value you entered for each name is remembered and offered as the default next time. `-- param: name description` lines are shown as hints.

**SQL Run**
- Read-only SQL runs in parallel. If any keyword that may modify data is found (INSERT, UPDATE, DELETE, CREATE, ALTER, DROP, SET, …), it runs one connection at a time after typing `yes`, and stops at the first failure. Detection is keyword-based (also inside comments/strings), so it errs on the safe side.
- Oracle runs the whole file as one transaction: ROLLBACK on error, COMMIT at the end. A missing final `;`/`/` is added automatically.
- Results: `<state dir>/sqlrun/<timestamp>/` — `query.sql`, one result file per connection, `summary.csv`.
- **Pick a SQL file with fzf**: lists `.sql` files under the SQL folder (`Settings → SQL folder`, default: current directory, recursive, hidden folders excluded) with a preview. `Esc` → type a path.

**Monitor** — presets live in `sql/mysql`, `sql/pg`, `sql/ora`. Add a `.sql` file and it appears in the menu:
```sql
-- title: Title shown in the menu
-- engine: mariadb        (optional: show only for mariadb or mysql)
-- vertical: yes          (optional: vertical output; not for Oracle)
SELECT ...;
```

**Backup** — written to `<backup dir>/<folder>/<connection>/<connection>__<db>__<timestamp>[__schema].<ext>`.
MySQL-family: `--databases <db>` (or `--all-databases`), default options `--single-transaction --quick --routines --triggers --events --hex-blob`.
PostgreSQL: one file per DB, `custom` (`.dump`) or `plain` (`.sql.gz`).
Oracle: **DDL extraction** (DBMS_METADATA → local `.sql.gz`, no data) and/or **expdp** (dump created in the server DIRECTORY, default `DATA_PUMP_DIR`; only the log is local).
Dumps are written as `.part` and renamed only on success. Optional retention (delete backups older than N days).

**TLS for MariaDB / MySQL** — MariaDB client 11.4+ verifies server certificates by default, so servers using a private CA (e.g. Amazon RDS with MariaDB ≤ 10.x) fail with *"Certificate verification failure"*. Set a CA file once in `Settings → SSL CA file` (option 1 downloads the Amazon RDS global bundle) and it is applied to every MySQL-family connection:
- MariaDB client: `--ssl-ca=FILE --ssl-verify-server-cert`
- MySQL client: `--ssl-ca=FILE --ssl-mode=VERIFY_CA`
- Per-connection override in `db.conf`: `ssl_ca = other.pem` or `ssl_verify = off`

Manual download of the RDS bundle:
```bash
curl -fsSL -o ~/.config/dbctl/rds-global-bundle.pem https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
```
```powershell
Invoke-WebRequest -UseBasicParsing -Uri https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem -OutFile "$env:APPDATA\dbctl\rds-global-bundle.pem"
```

**Oracle privileges** — most Monitor presets and Health Check details need `SELECT_CATALOG_ROLE` (or equivalent `v$`/`dba_` access). DDL extraction of other schemas needs `SELECT_CATALOG_ROLE`; expdp of other schemas needs `DATAPUMP_EXP_FULL_DATABASE`.

### Files

| | bash | PowerShell |
|---|---|---|
| Connection file | `~/.config/dbctl/db.conf` | `%APPDATA%\dbctl\db.conf` |
| Tool settings | `~/.config/dbctl/dbctl.rc` | `%APPDATA%\dbctl\dbctl.rc` |
| History, Health Check CSV, SQL Run results, Monitor reports | `~/.local/state/dbctl/` | `%LOCALAPPDATA%\dbctl\` |
| Backups (default) | `~/dbctl_backup/` | `%USERPROFILE%\dbctl_backup\` |
| Personal queries (query panel) | `~/.config/dbctl/queries/` | `%APPDATA%\dbctl\queries\` |
| Last values entered in the query panel | `~/.local/state/dbctl/query_params` | `%LOCALAPPDATA%\dbctl\query_params` |
| Temporary files | `$TMPDIR/dbctl.XXXXXX/` (mode 700, removed on exit) | `%TEMP%\dbctl.xxxx\` (removed on exit) |

bash honours `XDG_CONFIG_HOME` / `XDG_STATE_HOME`.

Environment variables: `DBCTL_CONF` (connection file), `DBCTL_NOCLEAR` (don't clear the screen), `NO_COLOR` (no colours).

### Migrating from `dbconn`

This tool was previously called `dbconn`. On the first run, `dbctl` copies the old settings and history (`~/.config/dbconn`, `~/.local/state/dbconn` / `%APPDATA%\dbconn`, `%LOCALAPPDATA%\dbconn`) to the new locations, renames `dbconn.rc` to `dbctl.rc` and rewrites paths inside it. The old folders are left untouched. The old environment variables `DBCONN_CONF` / `DBCONN_NOCLEAR` are still recognised. Backups stay where they are (a saved `BACKUP_DIR` is kept). Remove the old `dbconn` symlink / PATH entry yourself.

### Extending

Add a file to `modules/` and register it; it shows up in the main menu (numbers ≥ 90 are listed at the bottom).

```bash
# bash/modules/08_myfeature.sh
register_menu 8 "My Feature" mod_myfeature
mod_myfeature() {
    load_conf_or_warn "My Feature" || return
    while ui_pick_targets "My Feature"; do              # → TARGET_IDX, TARGET_LABEL
        local i; for i in "${TARGET_IDX[@]}"; do
            db_query "$i" "SELECT 1" && echo "${C_NAME[i]}: $Q_OUT"
        done
        pause
    done
}
```
```powershell
# powershell/modules/08_MyFeature.ps1   (save as UTF-8 with BOM)
Register-Menu 8 'My Feature' 'Mod-MyFeature'
function Mod-MyFeature {
    if (-not (Load-ConfOrWarn 'My Feature')) { return }
    while (Select-Targets 'My Feature') {
        foreach ($i in $script:TargetIdx) {
            $rc = Invoke-DbQuery $i 'SELECT 1'
            Write-Host "$($script:Conns[$i].Name): rc=$rc $($script:QOut)"
        }
        Pause-Key
    }
}
```

### Known limitations

- Pressing Ctrl+C inside an interactive client to cancel a query may also exit the dbctl menu after the client returns (PowerShell).
- Oracle `sqlplus` interactive output: set `NLS_LANG` (e.g. `KOREAN_KOREA.KO16MSWIN949` on Windows) if non-ASCII text is garbled.
- SQL Run detects modifying SQL by keywords, not by parsing; review before typing `yes`.
- Query panel (PowerShell): pasting into the left pane uses Windows Terminal's Ctrl+V key binding via SendKeys. If it doesn't paste (custom key bindings, focus changed), the query is still on the clipboard — click the left pane and press Ctrl+V / right-click, or set `Settings → 28` to `copy`.
- Query panel (Oracle): `sqlplus` accepts at most 2499 characters per line, so longer queries are copied to the clipboard (multi-line) instead of being typed.

### License

[MIT](LICENSE)

---

<a id="한국어"></a>
## 한국어

### 주요 기능

| 메뉴 | 설명 |
|---|---|
| **1) DB Connect** | 폴더 → 커넥션을 고르면 해당 클라이언트(`mariadb`/`mysql`, `psql`, `sqlplus`)로 접속. **쿼리 패널**을 켜면 화면이 나뉘어 오른쪽에 엔진별 자주 쓰는 쿼리 목록이 뜸 (tmux / Windows Terminal) |
| **2) Search** | 이름·폴더·호스트·DB·엔진으로 검색하거나 `fzf` 로 바로 찾아 접속 |
| **3) Recent** | 최근 접속한 커넥션 |
| **4) Health Check** | TCP → 로그인 → 버전 조회를 동시에 점검. 대상이 하나면 서버 상세 정보(read_only·복제 역할, 가동시간, 세션 수 등)도 표시. CSV 저장 |
| **5) SQL Run** | 같은 SQL(직접 입력 또는 `fzf` 로 고른 `.sql` 파일)을 커넥션 하나 / 폴더 / 검색 결과 / 전체에 실행. 조회 SQL 은 동시 실행, 변경 가능 SQL 은 `yes` 확인 후 한 대씩 실행하고 실패하면 중단 |
| **6) Monitor** | 엔진별 프리셋: 실행 중 세션, 긴 쿼리, 락 대기, 트랜잭션, 크기, 복제, 주요 상태값·설정값. `.sql` 파일로 프리셋 추가 가능 |
| **7) Backup** | `mariadb-dump`/`mysqldump`, `pg_dump`, Oracle DDL 추출 / Data Pump(`expdp`). 압축, 보관기간 |
| **99) Settings** | 접속 정보 파일 경로, fzf, 운영 DB 보호, 동시 실행 수·타임아웃, 백업 옵션, TLS CA 파일, SQL 폴더 등 |

- **폴더 관리**: 커넥션을 폴더(카테고리)별로 묶어서 보여줍니다.
- **운영 DB 보호**: `env = prod` 이거나 폴더명이 운영 패턴(`prod*` 등)과 맞으면 빨간 `[PROD]` 표시, 접속 전 확인, 클라이언트 프롬프트에 `[PROD]` 표시.
- **비밀번호를 명령행에 노출하지 않음** (`ps`·작업 관리자에 보이지 않음):
  MySQL 계열은 임시 옵션 파일(`--defaults-extra-file`), PostgreSQL 은 자식 프로세스에만 `PGPASSWORD`, Oracle 은 `/nolog` + 임시 `CONNECT` 스크립트.
- **CLI 모드**: 스크립트·cron 용 (`dbctl -H`, `dbctl -e "SQL" 대상`, `dbctl -B 대상`), 종료코드 제공.
- **확장 쉬움**: 메뉴 1개 = `modules/` 파일 1개, Monitor 프리셋은 일반 `.sql` 파일.

### 저장소 구조

```
dbctl/
├── README.md
├── LICENSE
├── db.conf.sample        접속 정보 샘플 (공용)
├── sql/                  Monitor 프리셋 (공용): mysql/, pg/, ora/
├── queries/              쿼리 패널용 쿼리 (팀 공용): mysql/, pg/, ora/
├── bash/                 bash 버전
│   ├── dbctl.sh          진입점
│   ├── update.sh         zip / tar.gz / 폴더로 업데이트 (git 불필요)
│   ├── lib/              common, config, history, connect, ui, qpanel
│   └── modules/          01_connect … 07_backup, 99_settings
└── powershell/           PowerShell 버전
    ├── dbctl.ps1         진입점
    ├── dbctl.cmd         실행 정책과 관계없이 실행하는 런처
    ├── install.ps1       설치 스크립트 (PATH, 실행 정책, 샘플 conf)
    ├── update.ps1        zip / tar.gz / 폴더로 업데이트 (git 불필요)
    ├── lib/
    └── modules/
```

### 의존성

사용하는 엔진의 클라이언트만 설치하고 `PATH` 에 있어야 합니다.

| | bash 버전 | PowerShell 버전 |
|---|---|---|
| 셸 | bash **4.3 이상** (GNU coreutils 또는 macOS BSD 명령) | Windows PowerShell **5.1** (.NET Framework 4.6+) 또는 PowerShell **7.x** |
| MariaDB / MySQL | `mariadb` 또는 `mysql` | `mariadb.exe` 또는 `mysql.exe` |
| PostgreSQL | `psql` | `psql.exe` |
| Oracle | `sqlplus` (Instant Client Basic + SQL\*Plus) 또는 SQLcl `sql` | `sqlplus.exe` 또는 `sql.exe` |
| 백업 | `mariadb-dump`/`mysqldump`, `pg_dump`, `expdp` (Instant Client Tools), `gzip` | 같은 `.exe` 도구, gzip 은 내장(.NET) |
| 선택 | `fzf`(검색), `less`(결과 보기), `zstd`, `curl` 또는 `wget`(CA 다운로드), `tmux`(쿼리 패널) | `fzf`, `less`, `zstd`, Windows Terminal(쿼리 패널) |

설치 예:

```bash
# Debian / Ubuntu
sudo apt install mariadb-client postgresql-client fzf
# RHEL / Rocky / Amazon Linux
sudo dnf install mariadb postgresql fzf
# macOS (Homebrew) — macOS 기본 bash 는 3.2 이므로 새 bash 를 먼저 설치
brew install bash fzf mariadb libpq          # mariadb 대신 mysql-client 도 가능
echo 'export PATH="$(brew --prefix libpq)/bin:$PATH"' >> ~/.zshrc   # psql (libpq 는 keg-only)
```
```powershell
# Windows
winget install junegunn.fzf
# MariaDB: MariaDB MSI 에서 "Client Programs" 만 선택 (또는 MySQL Installer)
# PostgreSQL: 설치 프로그램에서 "Command Line Tools" 만 선택
# Oracle: Instant Client Basic + SQL*Plus (+ Tools) zip 을 한 폴더에 풀고 PATH 추가
```

설치 상태 확인: `99) Settings → 필요 프로그램 설치 확인`

### 설치

#### bash (Linux · macOS · WSL)

```bash
git clone https://github.com/moonn6pence/dbctl.git ~/tools/dbctl
mkdir -p ~/bin
ln -s ~/tools/dbctl/bash/dbctl.sh ~/bin/dbctl           # ~/bin 이 PATH 에 있어야 함

mkdir -p ~/.config/dbctl
cp ~/tools/dbctl/db.conf.sample ~/.config/dbctl/db.conf
chmod 600 ~/.config/dbctl/db.conf
vi ~/.config/dbctl/db.conf

dbctl
```

업데이트: `git -C ~/tools/dbctl pull`

macOS: macOS 기본 BSD 명령만으로 동작합니다 (GNU coreutils 불필요). Homebrew 로 설치한 bash 가 `PATH` 에서 `/bin/bash` 보다 앞에 있어야 합니다 (`bash --version` 이 4.3 이상). `dbctl` 은 `#!/usr/bin/env bash` 로 시작합니다.

#### PowerShell (Windows)

```powershell
git clone https://github.com/moonn6pence/dbctl.git C:\tools\dbctl
# (또는 GitHub 의 "Code → Download ZIP" 으로 받아 압축 해제)

powershell -ExecutionPolicy Bypass -File C:\tools\dbctl\powershell\install.ps1
```

`install.ps1` 이 하는 일 (관리자 권한 불필요):
1. 다운로드한 파일의 차단 표시 해제
2. 스크립트 실행이 막혀 있으면 현재 사용자 실행 정책을 `RemoteSigned` 로 바꿀지 물어봄
3. `powershell\` 폴더를 사용자 `PATH` 에 추가
4. `%APPDATA%\dbctl\db.conf` 가 없으면 샘플로 생성

**새** 터미널을 열고 `dbctl` 을 실행합니다. 접속 정보 편집: `notepad $env:APPDATA\dbctl\db.conf` (**UTF-8** 로 저장).
그룹 정책 등으로 실행 정책을 바꿀 수 없으면 `dbctl.cmd` 를 쓰세요. 그 실행에 한해 `-ExecutionPolicy Bypass` 로 실행합니다.

업데이트: `git -C C:\tools\dbctl pull` (git 을 쓸 수 없으면 다음 항목 참고)

> 일반 콘솔이나 Windows Terminal 을 쓰세요. PowerShell ISE 에서는 대화형 DB 클라이언트가 동작하지 않습니다.

#### git 없이 업데이트 (폐쇄망 등)

설치한 PC 에서 GitHub 에 접근할 수 없으면, 인터넷이 되는 PC 에서 zip 을 만들어 반입한 뒤 업데이트 스크립트를 실행합니다.
접속 정보 파일, 설정, 이력은 설치 폴더 밖에 있어서 그대로 유지됩니다.

**1. zip 만들기** (저장소가 있는 PC)
```bash
cd ~/tools/dbctl && git pull
git archive --format=zip --prefix=dbctl/ -o ~/dbctl-$(date +%Y%m%d).zip main
```
또는 GitHub 에서 **Code → Download ZIP**. 줄바꿈은 `.gitattributes` 를 따릅니다 (`.sh` LF, `.ps1` CRLF).

**2. Windows (PowerShell)**
```powershell
update.ps1 C:\transfer\dbctl-20261209.zip          # dbctl 의 powershell\ 폴더가 PATH 에 있음
update.ps1 -Rollback                                 # 직전 버전으로 되돌리기
```

**3. WSL / Linux (bash)**
```bash
~/tools/dbctl/bash/update.sh /mnt/c/transfer/dbctl-20261209.zip    # zip, tar.gz, 압축을 푼 폴더 모두 가능
~/tools/dbctl/bash/update.sh --rollback
```
WSL 에서 Windows 설치 폴더를 바로 쓰는 경우(`ln -s /mnt/c/tools/dbctl/bash/dbctl.sh ~/bin/dbctl`)에는 Windows 에서만 업데이트하면 됩니다. `update.ps1` 이 `.sh` 파일의 줄바꿈도 LF 로 맞춥니다.

스크립트가 하는 일: 현재 → 새 버전을 보여주고 확인, 기존 폴더를 `<dbctl>.bak.<시각>` 으로 백업, 새 버전 배치, `sql/` 과 `modules/` 에 직접 추가한 파일 중 새 버전에 없는 것을 복원, 차단 표시 해제와 줄바꿈 보정, `install.ps1` 실행(PowerShell) 또는 `~/bin/dbctl` 링크가 없으면 생성(bash), 최근 백업 3개만 보관(`-Keep` / `--keep N`, 0 = 모두 보관). git clone 폴더에서는 실행하지 않습니다(`git pull` 사용). 옵션: `-Yes`/`-y`(확인 없이), `-Dest`/`--dest 폴더`, `-NoInstall`.

**처음 한 번만** — 설치된 버전에 업데이트 스크립트가 아직 없으면, 새 zip 안의 스크립트를 설치 폴더를 지정해 실행합니다.
```powershell
Expand-Archive C:\transfer\dbctl-20261209.zip C:\transfer\dbctl-new
C:\transfer\dbctl-new\dbctl\powershell\update.ps1 C:\transfer\dbctl-20261209.zip -Dest C:\tools\dbctl
```
```bash
/mnt/c/transfer/dbctl-new/dbctl/bash/update.sh /mnt/c/transfer/dbctl-20261209.zip --dest ~/tools/dbctl
```

### 접속 정보 파일 (`db.conf`)

INI 형식이며 `[섹션]` 하나가 커넥션 하나입니다.

```ini
[prod-order-db]
folder   = production
engine   = mariadb            # mariadb | mysql | postgresql | oracle
endpoint = prod-order.xxxx.ap-northeast-2.rds.amazonaws.com
port     = 3306               # 생략 시 3306 / 5432 / 1521
username = admin
password = secret             # 비우면 접속할 때 입력
database = orders

[prod-erp-ora]
folder   = production
engine   = oracle
endpoint = prod-erp.xxxx.rds.amazonaws.com
username = admin
password = secret
database = ORCL               # Oracle 은 서비스 이름
schema   = ERP, HR            # 백업할 스키마 (생략 시 접속 계정)
```

| 키 | 설명 |
|---|---|
| `folder` | 메뉴에 표시할 폴더(카테고리). 기본 `default` |
| `engine` | `mariadb`, `mysql`, `postgresql`, `oracle` (`aurora-mysql`, `postgres` 같은 별칭도 가능) |
| `endpoint`, `port` | 호스트와 포트 |
| `username`, `password` | 비밀번호를 비우면 접속할 때 입력, Health Check 는 로그인 검사 생략 |
| `database` | DB 이름 (Oracle 은 서비스 이름) |
| `env` | `prod` / `production` / `prd` / `live` 이면 운영 DB. 생략하면 폴더명을 운영 패턴(Settings)과 비교 |
| `options` | 클라이언트에 그대로 넘길 추가 옵션 |
| `ssl_ca`, `ssl_verify` | MySQL 계열 전용. 커넥션별 CA 파일 / `on`·`off` (Settings 보다 우선) |
| `sid`, `tns` | Oracle: SID 로 접속, 또는 tnsnames 별칭·전체 접속 문자열 (`endpoint` 생략 가능). 우선순위 `tns` > `sid` > `database` |
| `schema`, `role` | Oracle: 백업 대상 스키마, `role = sysdba` 등 |

`#` 또는 `;` 로 시작하는 줄은 주석입니다. 비밀번호에 `#` 이 들어갈 수 있어 값 뒤 인라인 주석은 지원하지 않습니다.

접속 정보 파일 결정 순서: `-c 파일` 옵션 → `DBCTL_CONF` 환경변수 → Settings 에 저장한 경로 → 기본 경로

### 사용법

#### 메뉴

인자 없이 `dbctl` 을 실행합니다. 번호 입력 후 엔터, `0` 은 뒤로, `q` 는 종료.
Health Check, SQL Run, Backup 은 먼저 대상을 고릅니다: **커넥션 하나 / 폴더 / 검색어 / 전체**.

#### 명령행

```bash
dbctl                                    # 메뉴
dbctl prod-order-db                      # 바로 접속 (이름 일치 → 즉시, 여러 건이면 선택)
dbctl -l                                 # 커넥션 목록
dbctl -H                                 # 전체 Health Check (실패가 있으면 exit 1)
dbctl -H prod-order-db                   # 단일 DB 점검 + 상세 정보
dbctl -H staging -o hc.csv               # 폴더 점검 + CSV 저장
dbctl -e "SELECT count(*) FROM orders" prod-order-db
dbctl -T -e "SELECT * FROM users" prod-user-pg        # TSV 출력 (Oracle 은 CSV)
dbctl -f ./check.sql staging             # 폴더 전체에 SQL 파일 실행 → 요약 + 결과 파일
dbctl -y -e "UPDATE t SET ..." stg-db    # 변경 SQL 은 -y 필요
dbctl -B production                      # 폴더 백업
```

`대상` = 커넥션 이름 | `폴더/이름` | 폴더명 | 검색어 | `ALL`

| 옵션 | bash | PowerShell | 설명 |
|---|---|---|---|
| 접속 정보 파일 | `-c 파일` | `-c 파일` / `-Conf` | 이번 실행에만 다른 파일 사용 |
| 목록 | `-l` | `-l` / `-List` | 커넥션 목록 |
| 점검 | `-H [대상]` | `-H` / `-Health` | Health Check |
| SQL | `-e "SQL" 대상` | `-e` / `-Sql` | SQL 실행 |
| SQL 파일 | `-f 파일 대상` | `-f` / `-SqlFile` | SQL 파일 실행 |
| 백업 | `-B 대상` | `-B` / `-Backup` | 백업 |
| 결과 저장 | `-o 파일` (`-H` 와 함께) | `-o` / `-Out` (`-H`, 또는 대상 1건의 `-e`/`-f`) | 결과 파일 저장 |
| TSV | `-T` | `-T` / `-Tsv` | `-e`/`-f` 결과를 TSV 로 |
| 변경 허용 | `-y` | `-y` / `-Yes` | 변경 SQL(INSERT/UPDATE/DDL 등) 실행 허용 |
| 버전 / 도움말 | `-V` / `-h` | `-V` / `-Help` | |

종료코드: `0` 모두 성공, `1` 하나 이상 실패, `2` 사용법 오류 (`-y` 없이 변경 SQL 실행 포함)

PowerShell 참고: 옵션을 붙여 쓸 수 없습니다(`-Ty` ✗ → `-T -y` ✓). `-h` 는 `-Health` 로 해석되므로 도움말은 `-Help`. 결과 파일은 `>` 대신 `-o 파일` (Windows PowerShell 5.1 의 `>` 는 UTF-16 으로 저장).

cron 예 (bash):
```cron
0 3 * * *     $HOME/bin/dbctl -B production >> $HOME/dbctl_backup/backup.log 2>&1
*/10 * * * *  $HOME/bin/dbctl -H || echo "DB 점검 실패" | mail -s dbctl me@example.com
```

### 기능 상세

**쿼리 패널 (DB Connect)**
- 접속하면 화면이 나뉘어 왼쪽은 클라이언트, 오른쪽은 그 엔진의 자주 쓰는 쿼리 목록이 나옵니다 (`fzf` 검색 + 미리보기, 없으면 번호 목록). 창 이동은 마우스 클릭 또는 `Ctrl-b ←/→` (tmux) / `Alt+←/→` (Windows Terminal).
- 쿼리를 고르고 자리표시자 값을 넣으면, 주석을 뺀 한 줄로 왼쪽 클라이언트에 보냅니다:
  - `insert` (기본): 클라이언트 입력 줄에 넣기만 하고 Enter 는 직접
  - `execute`: 넣고 바로 실행 — **운영 DB 는 항상 insert 로 바뀜**
  - `copy`: 클립보드에 복사만
  - 패널에서 쿼리별로 `i` / `x` / `c` 를 눌러 골라도 됩니다.
- bash 는 **tmux** 를 사용합니다 (tmux 밖이면 이번 접속용 tmux 를 따로 띄우고, tmux 안이면 현재 창을 분할). PowerShell 은 **Windows Terminal** (`wt split-pane`) 을 사용하고, 쿼리를 클립보드에 넣은 뒤 왼쪽 창에 붙여넣습니다 (SendKeys 로 Ctrl+V).
- `Settings → 27` 쿼리 패널 `auto` (쓸 수 있고 터미널 폭이 120칸 이상이면 사용) / `on` / `off`, `28` 보내기 방식, `29` 패널 폭(%), `30` 쿼리 폴더. tmux / Windows Terminal 이 없거나 `off` 면 예전과 똑같이 접속합니다.
- 쿼리 파일: 공용은 저장소의 `queries/<mysql|pg|ora>/` (git 으로 관리), 개인은 `~/.config/dbctl/queries/<…>/` (`%APPDATA%\dbctl\queries\<…>\`). 같은 파일 이름이면 개인 것이 우선이고, 패널에서 공용 쿼리를 편집하면 개인 폴더로 복사한 뒤 편집합니다. 파일 이름 순으로 정렬됩니다 (`110_…`, `210_…` = 분류 순서).
```sql
-- title: 권한 · 사용자에게 직접 부여된 테이블 권한
-- param: user     조회할 사용자
-- param: schemas  사용자 스키마 (쉼표로 여러 개)
SELECT ...
WHERE grantee.rolname = {{user:str}}
  AND c.relkind IN ({{kinds:list=r,p,v,m,f}})
  AND n.nspname IN ('pg_catalog', 'information_schema', {{schemas:list}})
  AND ... LIMIT {{limit:num=20}};
```
  | 자리표시자 | 입력 | 들어가는 값 |
  |---|---|---|
  | `{{이름:str}}` | `app_user` | `'app_user'` (따옴표 이스케이프) |
  | `{{이름:list}}` | `sales, billing` | `'sales', 'billing'` |
  | `{{이름:num}}` | `20` | `20` (숫자만 허용) |
  | `{{이름}}` / `{{이름:raw}}` | `sales.orders` | `sales.orders` (그대로: 식별자, 키워드) |
  | `{{이름=기본값}}` | 엔터 | 기본값 |

  이름별로 마지막에 입력한 값을 기억해 다음에 기본값으로 보여줍니다. `-- param: 이름 설명` 줄은 입력할 때 안내로 표시됩니다.

**SQL Run**
- 조회 SQL 은 동시 실행. 데이터를 바꿀 수 있는 단어(INSERT, UPDATE, DELETE, CREATE, ALTER, DROP, SET 등)가 하나라도 있으면 `yes` 입력 후 한 대씩 실행하고, 실패하면 이후 대상은 실행하지 않습니다. 단어 기준으로 감지하므로(주석·문자열 포함) 안전한 쪽으로 오탐할 수 있습니다.
- Oracle 은 파일 전체를 한 트랜잭션처럼 실행합니다: 에러 시 ROLLBACK, 모두 성공하면 마지막에 COMMIT. 마지막 문장의 `;`/`/` 가 빠져 있으면 자동 보정.
- 결과: `<이력 폴더>/sqlrun/<시각>/` 에 `query.sql`, 커넥션별 결과 파일, `summary.csv`.
- **fzf 로 SQL 파일 선택**: SQL 폴더(`Settings → SQL 파일 폴더`, 기본 현재 폴더, 하위 폴더 포함, 숨김 폴더 제외)의 `.sql` 을 미리보기와 함께 검색. `Esc` → 경로 직접 입력.

**Monitor** — 프리셋은 `sql/mysql`, `sql/pg`, `sql/ora` 에 있으며 `.sql` 파일을 추가하면 메뉴에 나타납니다.
```sql
-- title: 메뉴에 표시할 제목
-- engine: mariadb        (선택: mariadb 또는 mysql 에서만 표시)
-- vertical: yes          (선택: 세로 출력, Oracle 제외)
SELECT ...;
```

**Backup** — `<백업 폴더>/<폴더>/<커넥션>/<커넥션>__<DB>__<시각>[__schema].<확장자>` 로 저장.
MySQL 계열: `--databases <DB>` (미지정 시 `--all-databases`), 기본 옵션 `--single-transaction --quick --routines --triggers --events --hex-blob`.
PostgreSQL: DB 마다 파일 1개, `custom`(`.dump`) 또는 `plain`(`.sql.gz`).
Oracle: **DDL 추출**(DBMS_METADATA → 로컬 `.sql.gz`, 데이터 제외) 및/또는 **expdp**(서버 DIRECTORY, 기본 `DATA_PUMP_DIR` 에 덤프 생성, 로컬엔 로그만).
덤프는 `.part` 로 쓰고 성공했을 때만 최종 이름으로 바꿉니다. 보관기간을 지정하면 오래된 백업을 자동 삭제합니다.

**MariaDB / MySQL TLS** — MariaDB 클라이언트 11.4 이상은 서버 인증서를 기본으로 검증하므로, 사설 CA 를 쓰는 서버(예: MariaDB 10.x 이하 Amazon RDS)는 *"Certificate verification failure"* 로 실패합니다. `Settings → SSL CA 파일` 에 한 번 지정하면(1번은 Amazon RDS 번들 자동 다운로드) 모든 MySQL 계열 커넥션에 적용됩니다.
- MariaDB 클라이언트: `--ssl-ca=파일 --ssl-verify-server-cert`
- MySQL 클라이언트: `--ssl-ca=파일 --ssl-mode=VERIFY_CA`
- 커넥션별 예외: `db.conf` 에 `ssl_ca = 다른.pem` 또는 `ssl_verify = off`

RDS 인증서 번들 직접 받기:
```bash
curl -fsSL -o ~/.config/dbctl/rds-global-bundle.pem https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
```
```powershell
Invoke-WebRequest -UseBasicParsing -Uri https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem -OutFile "$env:APPDATA\dbctl\rds-global-bundle.pem"
```

**Oracle 권한** — Monitor 대부분과 Health Check 상세 정보는 `SELECT_CATALOG_ROLE`(또는 `v$`/`dba_` 조회 권한)이 필요합니다. 다른 스키마 DDL 추출은 `SELECT_CATALOG_ROLE`, 다른 스키마 expdp 는 `DATAPUMP_EXP_FULL_DATABASE` 가 필요합니다.

### 파일 위치

| | bash | PowerShell |
|---|---|---|
| 접속 정보 파일 | `~/.config/dbctl/db.conf` | `%APPDATA%\dbctl\db.conf` |
| 도구 설정 | `~/.config/dbctl/dbctl.rc` | `%APPDATA%\dbctl\dbctl.rc` |
| 접속 이력, Health Check CSV, SQL Run 결과, Monitor 리포트 | `~/.local/state/dbctl/` | `%LOCALAPPDATA%\dbctl\` |
| 백업 (기본) | `~/dbctl_backup/` | `%USERPROFILE%\dbctl_backup\` |
| 개인 쿼리 (쿼리 패널) | `~/.config/dbctl/queries/` | `%APPDATA%\dbctl\queries\` |
| 쿼리 패널 마지막 입력값 | `~/.local/state/dbctl/query_params` | `%LOCALAPPDATA%\dbctl\query_params` |
| 임시 파일 | `$TMPDIR/dbctl.XXXXXX/` (권한 700, 종료 시 삭제) | `%TEMP%\dbctl.xxxx\` (종료 시 삭제) |

bash 버전은 `XDG_CONFIG_HOME` / `XDG_STATE_HOME` 을 따릅니다.

환경변수: `DBCTL_CONF`(접속 정보 파일), `DBCTL_NOCLEAR`(화면 지우지 않음), `NO_COLOR`(색상 끔)

### `dbconn` 에서 옮겨오기

이 도구의 예전 이름은 `dbconn` 입니다. `dbctl` 을 처음 실행하면 예전 설정과 이력(`~/.config/dbconn`, `~/.local/state/dbconn` / `%APPDATA%\dbconn`, `%LOCALAPPDATA%\dbconn`)을 새 위치로 복사하고, `dbconn.rc` 를 `dbctl.rc` 로 바꾸면서 안의 경로도 새 위치로 고칩니다. 예전 폴더는 그대로 둡니다. 예전 환경변수 `DBCONN_CONF` / `DBCONN_NOCLEAR` 도 계속 인식합니다. 백업 파일은 옮기지 않으며 Settings 에 저장한 `BACKUP_DIR` 은 유지됩니다. 예전 `dbconn` 심볼릭 링크 / PATH 항목은 직접 지워 주세요.

### 기능 추가

`modules/` 에 파일을 추가하고 등록하면 메인 메뉴에 자동으로 나타납니다 (90 이상은 메뉴 아래쪽). 예시는 [English → Extending](#extending) 참고. PowerShell 모듈 파일은 **UTF-8 (BOM 포함)** 으로 저장해야 Windows PowerShell 5.1 에서 한글이 깨지지 않습니다.

### 알려진 제약

- (PowerShell) 대화형 클라이언트 안에서 Ctrl+C 로 쿼리를 취소하면, 클라이언트를 나간 뒤 dbctl 메뉴도 함께 종료될 수 있습니다.
- Oracle `sqlplus` 대화형 화면에서 한글이 깨지면 `NLS_LANG` 을 설정하세요 (Windows 예: `KOREAN_KOREA.KO16MSWIN949`).
- SQL Run 의 변경 SQL 감지는 단어 기준이며 SQL 을 해석하지 않습니다. `yes` 를 입력하기 전에 내용을 확인하세요.
- 쿼리 패널 (PowerShell): 왼쪽 창 붙여넣기는 Windows Terminal 의 Ctrl+V 단축키를 SendKeys 로 누르는 방식입니다. 붙여넣어지지 않으면(단축키 변경, 초점 이동 등) 쿼리는 클립보드에 있으니 왼쪽 창을 클릭하고 Ctrl+V / 마우스 오른쪽 클릭하거나, `Settings → 28` 을 `copy` 로 바꾸세요.
- 쿼리 패널 (Oracle): `sqlplus` 는 한 줄에 2499자까지만 받아서, 긴 쿼리는 입력 대신 여러 줄 그대로 클립보드에 복사합니다.

### 라이선스

[MIT](LICENSE)
