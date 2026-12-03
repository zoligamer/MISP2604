# MISP 2.5 on Ubuntu 26.04 — Summary of Fixes & Deployment Guide

## 1. Summary of Fixes Applied

| Component | What Failed Originally | Fix Applied in `INSTALL_MISP26.sh` |
| :--- | :--- | :--- |
| **Database Config (`database.php`)** | Copied `database.default.php` without replacing `'db login'` and `'db password'`, causing `SQLSTATE[HY000] [1045]`. | Used `sed` with pipe delimiters (`\|`) and an alphanumeric password to inject credentials, plus a fail-fast `grep` check. |
| **Admin Account (`admin@admin.test`)** | Saved a random password to `/root/misp_settings.txt` without creating or updating the user in MISP. | Added `cake userInit -q` and `cake Password "admin@admin.test" "$PASSWORD"` so the generated password works immediately. |
| **Core & App Settings (`core.php` / `config.php`)** | Left the default `Security.salt` placeholder and never linked MISP to its Python `venv`, URL, or GPG key. | Generated a 32-char `Security.salt` and ran `cake Admin setSetting` for `MISP.baseurl`, `MISP.python_bin`, `GnuPG.*`, and `MISP.live`. |
| **PHP Packages (`php-opcache`)** | `apt-get install php-opcache` aborted under `set -e` because OPcache is built into core PHP on Ubuntu 26.04. | Guarded installation with `apt-cache show php-opcache` so it installs only if packaged separately. |
| **File Permissions (`umask`)** | Global `umask 077` created `/etc/mysql/mariadb.conf.d/z-misp.cnf` as `0600` (`root:root`), preventing MariaDB from reading it. | Changed global `umask` to `022` and applied `chmod 600` explicitly to secrets (`misp_settings.txt`, SSL key, install log). |
| **Composer & Python `venv`** | `sudo -u www-data` without `-H` kept `HOME=/root` (breaking cache writes), and `pip` ran from `app/Config`. | Added `-H` (`sudo -H -u www-data`) and explicitly switched to `/var/www/MISP` before building `venv` and installing `requirements.txt`. |
| **APT Prompts & Worker RAM** | Unattended `apt-get upgrade` risked stalling on `dpkg` prompts, and 15 Supervisor workers wasted VM memory. | Added `DEBIAN_FRONTEND=noninteractive` with `--force-confdef`/`--force-confold`, and tuned Supervisor to 5 total workers (`2` default, `1` email, `2` cache). |

---

## 2. Deployment Steps for Tomorrow's School VM

1. **Pass the school VM's IP address or hostname at runtime** so `MISP.baseurl` and the TLS certificate match your lab network instead of defaulting to `misp.local`:
   ```bash
   sudo MISP_DOMAIN="10.x.x.x" MISP_BASEURL="[https://10.](https://10.)x.x.x" bash INSTALL_MISP26.sh
   ```
   *(Replace `10.x.x.x` with your school VM's actual IP or DNS name.)*

2. **Retrieve the generated admin credentials** once the script prints `Installation completed`:
   ```bash
   sudo cat /root/misp_settings.txt
   ```

3. **Verify background workers and MISP health** before starting your SOC tasks:
   ```bash
   sudo supervisorctl status
   sudo -H -u www-data /var/www/MISP/app/Console/cake Admin getSetting MISP.python_bin
   ```
   All five Supervisor worker processes (`misp-default`, `misp-email`, `misp-cache`) should show `RUNNING`, and `MISP.python_bin` should return `/var/www/MISP/venv/bin/python`.
