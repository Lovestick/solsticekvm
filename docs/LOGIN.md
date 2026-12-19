# Logins and password resets

The pod has three separate logins. None of them share a password.

| Login | Who | Where the secret is | Change it with |
| --- | --- | --- | --- |
| SSH / Debian | user `pod` | your SSH key, or the Debian password (image default `pod`/`pod`) | `passwd` |
| kvmd web UI, VNC, metrics | user `admin` (and any users you add) | `/etc/kvmd/htpasswd` (hashed). The installer's generated password is in `/root/kvmd-admin-password` | `sudo kvmd-htpasswd set admin` |
| Fallback page (port 8081) | anyone with the access code | `/etc/solsticekvm/token` | replace the file, restart `solsticekvm-web` |

Replace `<pod>` below with your pod's address. Never paste real passwords or tokens into an
issue or pull request.

## SSH

    ssh pod@<pod>

Key login is the easiest. From the machine you connect from:

    ssh-copy-id pod@<pod>

Change the `pod` user's Debian password (also used by `sudo`) after you log in:

    passwd

If you have SSH key access but forgot the password, and `sudo` asks for it, see
[Locked out](#locked-out) below.

## kvmd web UI (https://&lt;pod&gt;/)

Log in as `admin`. On first install, `kvmd/kvmd-trial.sh install` replaces PiKVM's default
`admin`/`admin` with a random password and saves it in a root-only file. Read it over SSH:

    sudo cat /root/kvmd-admin-password

The same login works for VNC (`kvmd-extras.sh vnc`, port 5900, VeNCrypt) and for metrics with
basic auth. If two-factor login is on (`kvmd-extras.sh totp`), type the password followed by the
6-digit code with no space.

### Change or reset the kvmd password

    sudo kvmd-htpasswd set admin       # asks for the new password twice
    sudo kvmd-htpasswd list            # users
    sudo kvmd-htpasswd set alice       # add another user
    sudo kvmd-htpasswd del alice

The change takes effect at once, no restart needed. This works even if you forgot the old
password, because it only needs `sudo` on the pod.

`/root/kvmd-admin-password` is not updated when you change the password. After a change, either
delete it (`sudo rm /root/kvmd-admin-password`) or write the new one there yourself. The installer
only generates a new random password when that file is missing or empty, so deleting it and
re-running `sudo ./kvmd/kvmd-trial.sh install` also resets `admin` to a fresh random password.

**`kvmd-htpasswd: command not found`?** kvmd lives in a Python venv under `/opt/kvmd`, which is not
on `PATH`. Installs from before the `/usr/local/bin` links were added need the full path:

    sudo /opt/kvmd/venv/bin/kvmd-htpasswd set admin

or re-run `sudo ./setup.sh update` (or `sudo ./kvmd/kvmd-trial.sh install`) to add the links.

### Turn off two-factor login

If you lost your authenticator app:

    sudo ./kvmd/kvmd-extras.sh remove totp     # or: sudo kvmd-totp del

## Fallback page (http://&lt;pod&gt;:8081/)

The old SolsticeKVM page runs when kvmd is not the boot default, or when kvmd's data area fails
to mount. It has no user name, only an access code given in the URL:

    sudo cat /etc/solsticekvm/token
    # then open http://<pod>:8081/#token=<that code>

Make a new code (the old link stops working):

    (umask 077; head -c 18 /dev/urandom | base64 | tr '+/' 'xy' | sudo tee /etc/solsticekvm/token >/dev/null)
    sudo systemctl restart solsticekvm-web

`install/uninstall.sh` keeps the token unless you pass `--purge`.

## Locked out

- **No SSH key and no password:** the pod has no local console. Get into fastboot
  ([docs/backup.md](backup.md#getting-into-fastboot)), RAM-boot a recovery image, mount the
  Debian root partition and set a new password with `chroot <mount> passwd pod`, or add your key
  to `<mount>/home/pod/.ssh/authorized_keys`. This needs the case open; it is not routine.
- **SSH works but `sudo` wants a forgotten password:** same as above, since every reset on this
  page needs root.
- **kvmd password forgotten:** SSH in and run `sudo kvmd-htpasswd set admin`.
- **Fallback token forgotten:** SSH in and `sudo cat /etc/solsticekvm/token`.
