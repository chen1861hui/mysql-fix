# mysql-fix

Scripts for when XAMPP's MariaDB (MySQL) stops working on Windows.

Paths default to `C:\xampp`. Use `-Xampp D:\xampp` if yours is somewhere else.

## 1. MySQL won't start: `fix-mysql.bat`

The usual cause is damaged system tables ("Can't open and lock privilege tables", "Aria recovery failed"). This repairs only those tables. Your databases and the InnoDB files are left alone.

1. Stops mysqld (clean shutdown first).
2. Copies `mysql\data` to `mysql\data_old_<timestamp>`. That folder is your full backup.
3. Replaces the Aria system tables (`mysql\*.MAI/.MAD/.frm`) and `aria_log*` from `mysql\backup`.
4. Adds `console` to `my.ini` if it is missing (see below).
5. Starts MySQL and checks it is still up after 30 seconds.

```
fix-mysql.bat                 # double-click, or:
fix-mysql.bat -NoStart        # repair the files only
```

### Why `console` must stay in my.ini

MariaDB 10.4 on Windows, started hidden without `console` (the XAMPP panel does this), writes part of its log into the system tables and damages them. With `console` on, `mysql_error.log` is no longer written. To see the log, run `mysql\bin\mysqld.exe --defaults-file=mysql\bin\my.ini --standalone` in a terminal.

## 2. It runs, but the log says "log sequence number … is in the future": `rebuild-mysql.bat`

This happens when `ib_logfile*` or `ibdata1` were copied from `mysql\backup` over a used data folder (older versions of `fix-mysql.bat` did this). MySQL runs, but it can crash again. This script removes the mismatch for good. **MySQL must be running.**

1. Counts the rows of every table.
2. Dumps each database to `C:\xampp\mysql-dumps\<timestamp>\<db>.sql` and checks each dump finished.
3. Shuts MySQL down cleanly and renames `mysql\data` to `mysql\data_old_rebuild_<timestamp>`.
4. Creates a fresh `mysql\data` from `mysql\backup`, starts MySQL and imports every dump.
5. Counts the rows again and compares them with step 1.

If anything fails after step 3, it puts the original folder back and restarts MySQL.

```
rebuild-mysql.bat
rebuild-mysql.bat -SkipDb klc_test
```

## Notes

- `rebuild-mysql.bat` takes `mysql`, `performance_schema`, `phpmyadmin` and `test` fresh from `mysql\backup`. With either script, MySQL users go back to the XAMPP defaults (root, no password).
- Each run writes a `*.log` next to the scripts.
- Delete the `data_old_*` folders and dumps once everything works.
- For big imports, raise these in `mysql\bin\my.ini`: `innodb_buffer_pool_size` (for example 1G), `innodb_log_file_size` (256M) and `innodb_log_buffer_size` (64M). Change them only after a clean shutdown.
