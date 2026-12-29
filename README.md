# idle-shutdown

**Version 1.0.0**

A small Bash script that automatically shuts down a Linux machine after a period of inactivity (default: 2 hours). Use it to save cost, power, or resources on any system that doesn't need to run around the clock.

## Where it works

The script runs inside the Linux operating system, so it does not depend on where that system is hosted. Any Linux machine that meets the requirements can use it: a physical server or desktop, a virtual machine on a hypervisor, or a cloud instance.

**Requirements:** Linux with Bash, `cron`, `who` and `/sbin/shutdown`; root access (the cron job runs as root); systemd for the graceful service shutdown described below.

| Environment | Works? | Notes |
|---|---|---|
| Physical server or desktop | Yes | The machine powers off. You turn it on again manually, or by Wake-on-LAN or IPMI. |
| VM on a hypervisor (VMware, KVM/libvirt, VirtualBox, Hyper-V, Proxmox) | Yes | The guest powers off. Start it again from the hypervisor. |
| Cloud VM (AWS EC2, Azure, Google Cloud, or any other provider) | Yes | See "After shutdown: platform behavior" for what is still billed. |
| Docker or other containers | Usually not | Typical containers have no cron, no systemd and no way to power off a host, so the script has nothing to run it or stop. Run it on the host or VM, and use `docker stop` or your orchestrator for containers. Only system containers that run systemd and cron behave like a normal machine. |

## How it works

The script runs periodically from cron and treats the machine as **idle** when both are true:

1. No logged-in terminal (SSH/console) has had keyboard activity within `IDLE_LIMIT` seconds.
2. The 1-minute load average is at or below `LOAD_MAX`.

Any activity refreshes a timer stored in `/run/idle-since`. Once the machine has been idle for `IDLE_LIMIT` seconds, it runs `shutdown -h now`. The timer resets on reboot.

## What happens at shutdown

When the idle limit is reached, the script runs `shutdown -h now "Auto shutdown: idle"`. On systemd-based distributions this is a normal, graceful shutdown, not a power cut:

1. Logged-in terminals (if any) receive the broadcast message `Auto shutdown: idle`. There is no extra warning period; the shutdown starts immediately.
2. systemd stops all services in reverse dependency order, sending SIGTERM first. Services started by systemd (for example database, search, log-pipeline or web services installed from packages) stop cleanly.
3. A service that has not stopped when its stop timeout expires (default 90 seconds, configurable per service with `TimeoutStopSec`) is killed with SIGKILL. Some services, such as Elasticsearch, ship a unit file with no stop timeout, so systemd waits for them to finish.
4. Processes started by hand (terminal, `nohup`, `tmux`, `screen`) receive SIGTERM, then SIGKILL. They stop gracefully only if they handle SIGTERM (for example `signal.signal(signal.SIGTERM, handler)` in Python). To get a clean stop and automatic start after boot, run such programs as systemd services.
5. Filesystems are unmounted and the machine powers off.

The script does not stop services itself. It relies on the normal shutdown sequence. If you need extra pre-shutdown steps (for example flushing data), add them to the script before the `shutdown` command.

## After shutdown: platform behavior

The script only powers off the operating system. What that means for cost or power depends on the platform:

| Platform | State after an OS shutdown | Billing / notes |
|---|---|---|
| Google Cloud (Compute Engine) | `TERMINATED` | Compute billing stops. Persistent disks and reserved static IPs are still billed. |
| AWS EC2 | `stopped` (default shutdown behavior) | Compute billing stops. EBS volumes and Elastic IPs are still billed. If the instance's "shutdown behavior" is set to `terminate`, the instance is deleted, so check this setting before using the script. |
| Azure | `Stopped` but still allocated | An OS shutdown does not deallocate the VM, so compute charges can continue. Deallocate it from the portal or with `az vm deallocate` to stop compute billing. |
| VMware, KVM, VirtualBox, Hyper-V, Proxmox | Powered off | Frees host CPU and memory; no cloud billing involved. |
| Physical machine | Powered off | Saves power. |

Platform behavior and pricing change, so confirm the details in your provider's documentation.

## Scenarios

| Scenario | What happens | Reason |
|---|---|---|
| Machine or VM is powered on and nobody ever logs in via SSH | Shuts down about `IDLE_LIMIT` after the first cron run (roughly 2 hours plus up to 5 minutes after boot) | No terminal activity and low load. `/run/idle-since` is created on the first run after boot, and cron does not depend on any SSH session. |
| Logged in and working (typing in a terminal) | Does not shut down | Terminal activity refreshes the timer on every cron run. |
| Logged in, but no typing for `IDLE_LIMIT` and load is low | Shuts down | The session counts as idle once its last keyboard activity is older than `IDLE_LIMIT`. |
| Browser SSH tab or SSH client left open and untouched | Shuts down after `IDLE_LIMIT` | An open session without keyboard activity is idle. |
| Log in shortly before the deadline (for example at 1h 50m) | Timer restarts; a full `IDLE_LIMIT` from your last activity | Activity resets the timer. |
| Long-running job or busy service keeps load above `LOAD_MAX` | Does not shut down | The machine counts as busy. Raise `LOAD_MAX` if idle services keep load high. |
| Using services remotely with no SSH login (web UI, API clients) | Shuts down after `IDLE_LIMIT` | Only terminal activity and CPU load are checked; network use is not detected. See Limitations. |
| Machine reboots | Timer starts again from the first cron run | `/run` is cleared on boot. |
| Cron is disabled or not running | Never shuts down | Nothing runs the script. Check with `systemctl is-enabled cron \|\| systemctl is-enabled crond`. |

## Limitations

- The script only looks at terminal sessions and load average on the machine it runs on. With several machines, a machine nobody logs into counts as idle even if its services are being used from elsewhere. Install it only where that is acceptable, or add your own "busy" check (for example, established connections on a service port) before the shutdown step.
- A short work pause is not a problem, but anything longer than `IDLE_LIMIT` without keyboard activity or load will shut the machine down. Choose `IDLE_LIMIT` to match how long you may be away.

## Settings

Pass as environment variables, or edit the defaults at the top of the script.

| Variable | Default | Meaning |
|---|---|---|
| `IDLE_LIMIT` | `7200` | Seconds idle before shutdown (2 hours) |
| `LOAD_MAX` | `0.5` | 1-min load average above this counts as busy |
| `DRY_RUN` | unset | If set, prints `WOULD SHUT DOWN NOW` instead of shutting down |

Tune `LOAD_MAX` to your machine's idle load (check `uptime`). For example, use about 1.5 on a 2-vCPU machine running Elasticsearch/Kibana.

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

**Recommended location:** keep the script at `/home/<user>/idle-shutdown.sh` (that is, `$HOME/idle-shutdown.sh`, where `<user>` is your login name). The script can run from any folder it was downloaded to, but one fixed, easy-to-remember path means you never have to search several folders to find it, and the same path is used in the cron entry, the start command and the tests below. If you choose another location, use that path everywhere instead.

```bash
git clone https://github.com/anandelk/idle-shutdown.git
cp idle-shutdown/idle-shutdown.sh "$HOME/idle-shutdown.sh"
chmod 700 "$HOME/idle-shutdown.sh"
```

Root runs the script, so keep it owned by you and not writable by others.

To pull updates later:

```bash
cd idle-shutdown && git pull
cp idle-shutdown.sh "$HOME/idle-shutdown.sh"
```

Find where the script is at any time: `ls -l "$HOME/idle-shutdown.sh"` or `cat /etc/cron.d/idle-shutdown`.

## Start command

Run once manually (needs root):

```bash
sudo "$HOME/idle-shutdown.sh"
```

Schedule it with cron (see below) for continuous monitoring.

## Cron schedule examples

Cron does not expand `$HOME` or `~` inside `/etc/cron.d` files, so the command below expands `$HOME` in your shell when it creates the file (note the double quotes). The cron entry then contains the full path, for example `/home/<user>/idle-shutdown.sh`.

Create `/etc/cron.d/idle-shutdown` (runs as root):

```bash
# Every 5 minutes (recommended)
echo "*/5 * * * * root $HOME/idle-shutdown.sh" | sudo tee /etc/cron.d/idle-shutdown
```

Other schedules, as they appear inside `/etc/cron.d/idle-shutdown` (replace `<user>` with your login name, or use the full path to your copy):

```cron
# Every minute
* * * * * root /home/<user>/idle-shutdown.sh

# Every 10 minutes
*/10 * * * * root /home/<user>/idle-shutdown.sh

# Every 5 minutes, weekdays only
*/5 * * * 1-5 root /home/<user>/idle-shutdown.sh

# Custom limit (1 hour) via env var
*/5 * * * * root IDLE_LIMIT=3600 /home/<user>/idle-shutdown.sh
```

Disable temporarily: `sudo rm /etc/cron.d/idle-shutdown`

## Testing command (20-second test)

Cron's minimum interval is 1 minute, so test by running the script directly with a short limit. **Do not type anything during the 25-second wait**: typing counts as activity and resets the timer.

**Dry run (no shutdown):**

```bash
sudo rm -f /run/idle-since
sudo bash -c "IDLE_LIMIT=20 LOAD_MAX=5 DRY_RUN=1 $HOME/idle-shutdown.sh; sleep 25; IDLE_LIMIT=20 LOAD_MAX=5 DRY_RUN=1 $HOME/idle-shutdown.sh"
```

Expected output after the wait: `WOULD SHUT DOWN NOW`

**Real test (the machine will power off):**

```bash
sudo rm -f /run/idle-since
sudo bash -c "IDLE_LIMIT=20 LOAD_MAX=5 $HOME/idle-shutdown.sh; sleep 25; IDLE_LIMIT=20 LOAD_MAX=5 $HOME/idle-shutdown.sh"
```

Your session drops and the machine powers off. Start it again from wherever it is hosted:

| Platform | Start command or action |
|---|---|
| Google Cloud | `gcloud compute instances start <vm-name> --zone <zone>` |
| AWS EC2 | `aws ec2 start-instances --instance-ids <instance-id>` |
| Azure | `az vm start --resource-group <group> --name <vm-name>` |
| KVM/libvirt | `virsh start <domain>` |
| VirtualBox | `VBoxManage startvm <vm-name>` |
| VMware, Hyper-V, Proxmox | Power on from the platform's console |
| Physical machine | Power button, Wake-on-LAN or IPMI |

After testing, no changes are needed: the production default is 7200 seconds unless `IDLE_LIMIT` is passed.

## Check status

```bash
cat /etc/cron.d/idle-shutdown                 # confirm schedule
date -d @$(cat /run/idle-since)               # when the current idle period started
```

## Notes

- Optional complement: your platform's own scheduler (for example, cloud instance schedules) to stop machines at fixed times.

## Changelog

- **1.0.0**: Initial release.
