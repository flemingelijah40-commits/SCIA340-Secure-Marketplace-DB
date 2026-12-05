# SCIA 340 — Secure Online Marketplace Database (marketplace_db)

A defense-in-depth PostgreSQL database security architecture and Python/Tkinter demonstrator implementing least-privilege role separation, forced Row-Level Security (RLS), append-only forensic auditing, parameterized application queries, automated security testing, and verified backup/recovery procedures.

## Repository Structure
- app/marketplace_gui.py: Python/Tkinter demonstrator (psycopg 3 parameterized queries + ORDER BY allowlisting)
- sql/01_schema.sql: 12 normalized tables, PK/FK constraints, CHECK invariants, pgcrypto password hashing
- sql/02_roles_and_grants.sql: Least-privilege roles, PUBLIC revocations, ownership separation
- sql/03_rls_policies.sql: FORCE RLS policies, transaction context, is_order_seller() helper
- sql/04_seed_data.sql: Synthetic marketplace users, listings, orders, messages, disputes
- sql/05_triggers_and_functions.sql: Append-only audit/review triggers and business integrity checks
- tests/security_tests.sql: 20-case transactional test harness (8 AUTH + 8 DENY + 4 TRIG)
- .env.example: Safe placeholder configuration template
- .gitignore: Excludes .env, .venv/, __pycache__/, and local backup dumps
- requirements.txt: Python dependencies (psycopg[binary], python-dotenv)

## Prerequisites
- PostgreSQL 15 or newer (with pgcrypto extension)
- Python 3.11 or newer

## Setup & Execution Instructions
1. Copy .env.example to .env and set DB_PASSWORD to match the app_user password in sql/02_roles_and_grants.sql (default: ChangeThisInDevOnly_Placeholder!).
2. Create the database and apply the SQL scripts in order:
   psql -U postgres -c "CREATE DATABASE marketplace_db;"
   psql -U postgres -d marketplace_db -f sql/01_schema.sql
   psql -U postgres -d marketplace_db -f sql/02_roles_and_grants.sql
   psql -U postgres -d marketplace_db -f sql/03_rls_policies.sql
   psql -U postgres -d marketplace_db -f sql/04_seed_data.sql
   psql -U postgres -d marketplace_db -f sql/05_triggers_and_functions.sql
3. Run the automated 20-case security test harness:
   psql -U postgres -d marketplace_db -f tests/security_tests.sql
4. Launch the Python GUI demonstrator:
   python -m venv .venv
   .\.venv\Scripts\Activate.ps1
   pip install -r requirements.txt
   python app/marketplace_gui.py

## Backup & Recovery Verification
pg_dump -U postgres -Fc -d marketplace_db -f backups/marketplace_backup.dump
psql -U postgres -c "CREATE DATABASE marketplace_restore_test OWNER db_owner;"
pg_restore -U postgres --no-owner --role=db_owner -d marketplace_restore_test backups/marketplace_backup.dump

