# idle-shutdown

**Version 1.0.0**

A small Bash script that automatically shuts down a Linux machine after a period of inactivity (default: 2 hours). Built for GCP test/lab VMs to save cost: an OS-level shutdown puts the VM in the `TERMINATED` state, which stops compute billing (persistent disks and reserved static IPs are still billed).

## How it works

The script runs periodically from cron and treats the machine as **idle** when both are true:

1. No logged-in terminal (SSH/console) has had keyboard activity within `IDLE_LIMIT` seconds.
2. The 1-minute load average is at or below `LOAD_MAX`.

Any activity refreshes a timer stored in `/run/idle-since`. Once the machine has been idle for `IDLE_LIMIT` seconds, it runs `shutdown -h now`. The timer resets on reboot.

## Settings

Pass as environment variables, or edit the defaults at the top of the script.

| Variable | Default | Meaning |
|---|---|---|
| `IDLE_LIMIT` | `7200` | Seconds idle before shutdown (2 hours) |
| `LOAD_MAX` | `0.5` | 1-min load average above this counts as busy |
| `DRY_RUN` | unset | If set, prints `WOULD SHUT DOWN NOW` instead of shutting down |

Tune `LOAD_MAX` to your VM's idle load (check `uptime`). For example, use about 1.5 on a 2-vCPU VM running Elasticsearch/Kibana.

## Prerequisite: install Git

Check whether Git is already installed:

```bash
git --version
```

If the command is not found, install Git with your distribution's package manager:

| Distribution | Install command |
|---|---|
| Debian / Ubuntu | `sudo apt-get update && sudo apt-get install -y git` |
| RHEL 8+ / CentOS Stream / Rocky / AlmaLinux / Fedora | `sudo dnf install -y git` |
| RHEL 7 / CentOS 7 / older Fedora | `sudo yum install -y git` |
| Amazon Linux | `sudo dnf install -y git` (AL2023) or `sudo yum install -y git` (AL2) |
| openSUSE / SLES | `sudo zypper install git` |
| Arch Linux | `sudo pacman -S git` |
| Alpine | `sudo apk add git` |

Official references:

- Git: Install for Linux (commands for every major distribution): <https://git-scm.com/install/linux>
- Git: Build from source (if your distribution ships an old version): <https://git-scm.com/install/source>
- Pro Git book, "Installing Git": <https://git-scm.com/book/en/v2/Getting-Started-Installing-Git>

Note: RHEL and its derivatives typically ship older Git versions, which is fine for cloning this repository.

Verify the installation:

```bash
git --version
```

No Git? You can also download the script without it:

```bash
curl -fsSL -o idle-shutdown.sh https://raw.githubusercontent.com/anandelk/idle-shutdown/main/idle-shutdown.sh
```

This works only if the repository is public. For a private repository, use Git with authentication.

## Install

```bash
git clone https://github.com/anandelk/idle-shutdown.git
cp idle-shutdown/idle-shutdown.sh /home/anandchauhan/idle-shutdown.sh
chmod 700 /home/anandchauhan/idle-shutdown.sh
```

Root runs the script, so keep it owned by you and not writable by others.

To pull updates later:

```bash
cd idle-shutdown && git pull
```

## Start command

Run once manually (needs root):

```bash
sudo /home/anandchauhan/idle-shutdown.sh
```

Schedule it with cron (see below) for continuous monitoring.

## Cron schedule examples

Create `/etc/cron.d/idle-shutdown` (runs as root):

```bash
# Every 5 minutes (recommended)
echo '*/5 * * * * root /home/anandchauhan/idle-shutdown.sh' | sudo tee /etc/cron.d/idle-shutdown
```

Other schedules:

```cron
# Every minute
* * * * * root /home/anandchauhan/idle-shutdown.sh

# Every 10 minutes
*/10 * * * * root /home/anandchauhan/idle-shutdown.sh

# Every 5 minutes, weekdays only
*/5 * * * 1-5 root /home/anandchauhan/idle-shutdown.sh

# Custom limit (1 hour) via env var
*/5 * * * * root IDLE_LIMIT=3600 /home/anandchauhan/idle-shutdown.sh
```

Disable temporarily: `sudo rm /etc/cron.d/idle-shutdown`

## Testing command (20-second test)

Cron's minimum interval is 1 minute, so test by running the script directly with a short limit. **Do not type anything during the 25-second wait**: typing counts as activity and resets the timer.

**Dry run (no shutdown):**

```bash
sudo rm -f /run/idle-since
sudo bash -c 'IDLE_LIMIT=20 LOAD_MAX=5 DRY_RUN=1 /home/anandchauhan/idle-shutdown.sh; sleep 25; IDLE_LIMIT=20 LOAD_MAX=5 DRY_RUN=1 /home/anandchauhan/idle-shutdown.sh'
```

Expected output after the wait: `WOULD SHUT DOWN NOW`

**Real test (the VM will stop):**

```bash
sudo rm -f /run/idle-since
sudo bash -c 'IDLE_LIMIT=20 LOAD_MAX=5 /home/anandchauhan/idle-shutdown.sh; sleep 25; IDLE_LIMIT=20 LOAD_MAX=5 /home/anandchauhan/idle-shutdown.sh'
```

Your SSH session drops and the VM shows as Stopped in the GCP console. Restart it:

```bash
gcloud compute instances start <vm-name> --zone <zone>
```

After testing, no changes are needed: the production default is 7200 seconds unless `IDLE_LIMIT` is passed.

## Check status

```bash
cat /etc/cron.d/idle-shutdown                 # confirm schedule
date -d @$(cat /run/idle-since)               # when the current idle period started
```

## Notes

- A browser SSH tab left open but untouched counts as idle after `IDLE_LIMIT`.
- Long-running jobs keep load above `LOAD_MAX` and block shutdown; adjust `LOAD_MAX` if the VM never shuts down.
- Optional complement: a GCP instance schedule (Compute Engine > Instance schedules) to stop the VM at fixed times.

## Changelog

- **1.0.0**: Initial release.
