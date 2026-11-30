# CivicAI on AWS EC2: step-by-step runbook (AWS Academy Learner Lab, macOS)

Follow this file from top to bottom. It is written for the **AWS Academy Data Engineering sandbox**
(not a personal AWS account) and for a **Mac** (Terminal, not PowerShell).
**Part A** is clicking in the lab portal and the AWS console. **Part B** is typing commands in
Terminal (on your Mac) and then on the server.

```text
   your Mac                         the internet                    the EC2 server (Ubuntu)
  ┌────────────┐   ssh (port 22)   ┌──────────┐    ┌─────────────────────────────────────────┐
  │ Terminal   │ ───────────────►  │          │ ─► │ systemd ─► uvicorn ─► FastAPI app ─► model │
  │ Postman    │   http (port 8000)│          │    │          (port 8000)   /home/ubuntu/civicai │
  └────────────┘ ───────────────►  └──────────┘    └─────────────────────────────────────────┘
```

---

## 0. Read this first: this is a timed sandbox, not your own AWS account

This is **not** a normal AWS account with its own billing. It is a shared classroom sandbox
("AWS Academy Learner Lab") with these rules, straight from the lab's own Readme:

| Rule | What it means for you |
| --- | --- |
| **Session timer** | The lab portal shows a countdown. **When it reaches 0:00, the session ends and everything you created (instance, key, IP, security group) is permanently deleted.** This is not like "stopping an instance to save money" — it is a hard wipe. |
| **Extend before it expires** | Click **Start Lab** again *before* the timer reaches zero to add time without losing anything. Do this proactively if a deployment session is going to run long. |
| **Budget is pre-set by the course** | You cannot create a Budgets alert (no Billing console access). The lab portal shows remaining budget itself, updated every 8-12 hours — don't expect it to be live. |
| **Region is fixed** | Only **us-east-1** (N. Virginia) and **us-west-2** (Oregon) work. Any other region shows access errors. This runbook uses **us-east-1**. |
| **Instance types restricted** | Only `nano`, `micro`, `small` sizes of the `t2`/`t3` families. We use `t3.micro`, which is allowed. |
| **Disk size restricted** | EBS volumes up to 35 GiB, types gp2/gp3/sc1/standard. The default 8 GiB gp3 is well inside this. |
| **No IAM user/role creation** | You cannot create IAM users, groups or roles (only service-linked roles). A pre-made role `LabRole` / instance profile `LabInstanceProfile` exists if you ever need an instance to call other AWS services — not needed for this project. |
| **A reusable key pair already exists** | In `us-east-1` only, a key pair named **`vockey`** is pre-provisioned. Use it instead of creating your own (see A5). |

**Practical consequence: do Part A and Part B in as few sittings as possible, and take your
screenshots as you go** (per `deploy/screenshot_checklist.md`) — if the session expires before you
grab them, they are gone along with the instance.

**Stop vs. session expiry are different things.** You can still use EC2's own **Stop instance** /
**Start instance** inside an active lab session as a short break (the server pauses, keeps its disk,
gets a new public IP on restart) — that part behaves like the AWS docs describe. The destructive event
is the *lab session* reaching 0:00, independent of whether the instance itself is running or stopped.

---

## The choices used in this runbook

| Item | Choice | Why (short) |
| --- | --- | --- |
| Region | **us-east-1** (N. Virginia) | One of only two regions the sandbox allows; `vockey` only exists here |
| AMI (operating system) | Ubuntu Server **24.04 LTS** (64-bit x86) — plain 22.04 is no longer offered in this sandbox's Quick Start list (only bundled with SQL Server 2022, which fails to launch on `t3.micro`) | Ships Python 3.12; we install Python 3.10 alongside it with the `deadsnakes` PPA, to match the version the model was built with (`models/model_meta.json`: 3.10.10) |
| Instance type | **t3.micro** (2 vCPU, 1 GiB memory) | Allowed size in the sandbox; the API needs about 160 MB |
| Key pair | **`vockey`** (pre-provisioned by the sandbox) | Reusing it avoids IAM/key-creation restrictions; download its `.pem` the first time you select it |
| Security group | `civicai-sg`: SSH 22 from **my IP only**, TCP 8000 from anywhere (demo) | Nothing else is open |
| Disk | default 8 GiB gp3 | Enough: system about 3 GB, Python packages about 1.5 GB; well under the sandbox's 35 GiB cap |
| Folder on the server | `/home/ubuntu/civicai` | Matches `deploy/civicai.service` |
| Port | 8000 | The API's port |

---

# PART A: the lab portal and the AWS console (you click, with screenshots)

Screenshots to take are listed in `deploy/screenshot_checklist.md` (it follows the same order).

## A0. Start the lab

1. On the course lab page, click **Start Lab**. Wait for the status dot to turn green and a
   countdown timer to appear.
2. Click **AWS** (next to Start Lab) to open the AWS Management Console in a new tab. If the tab
   does not open, allow pop-ups for the site and click again.
3. Keep the lab page open in a tab so you can see the timer and click **Start Lab** again to
   extend it if you are still working when it gets low.

*Why no billing alert step:* this sandbox has no Billing/Budgets console access; the course has
already capped your budget, and the lab page shows what is left.

## A1. Region

Top-right corner of the console: confirm it says **US East (N. Virginia) us-east-1**. If it shows
anything else, click it and switch. *Careful:* every resource lives in one region; if you cannot find
your instance later, check this corner first. (`us-west-2` also works per the sandbox rules, but then
`vockey` is not available and you would need to create your own key pair — stick to `us-east-1`.)

## A2. Start the launch wizard

Search bar: **EC2** > **Instances** > orange button **Launch instances**. **Name:** `civicai-api`.

## A3. Operating system (AMI)

**Application and OS Images > Quick Start > Ubuntu.** Open the AMI dropdown and search. Plain
**Ubuntu Server 22.04 LTS** is no longer offered in this sandbox's list — the only 22.04 entries bundle
**SQL Server 2022**, which fails to launch on `t3.micro` ("Microsoft SQL Server is not supported for
the instance type"). Instead pick **Ubuntu Server 24.04 LTS (HVM), SSD Volume Type**, architecture
**64-bit (x86)** — a plain Canonical image with nothing bundled, "Free tier eligible".
Only AMIs owned by Amazon are usable in this sandbox — the Quick Start Ubuntu option already is.

*Why this needs an extra step later:* the model was built with Python **3.10.10** and the API checks
the Python version at startup. Ubuntu 24.04 ships Python **3.12**, not 3.10. This is not a blocker —
Part B (step B5) installs Python 3.10 alongside the system one using the `deadsnakes` PPA, and the
virtual environment is built with that instead of the system `python3`. *Login name* for Ubuntu images
is always `ubuntu`.

## A4. Instance type

Pick **t3.micro** (2 vCPU, 1 GiB memory). This is one of the sizes the sandbox allows
(nano/micro/small, t2/t3 only). The running API uses about 160 MB of memory (measured); installing
packages needs a few hundred MB for a short time. Don't pick anything larger than `small` — the
sandbox will reject it.

## A5. Key pair — reuse `vockey`, do not create a new one

1. In **Key pair (login)**, open the dropdown and select **`vockey`**.
2. If this is the first time you have used `vockey` in this course, the console prompts you to
   download the private key. Click to download `vockey.pem`. **The sandbox keeps no copy: if you lose
   this file you cannot log in**, but since the whole sandbox resets when the session ends anyway, a
   lost key here just means re-downloading it next session (it will prompt again the first time you
   reuse `vockey`).
3. Move it **out of Downloads and out of the project folder**, into your `~/.ssh` folder:

```bash
mkdir -p ~/.ssh
mv ~/Downloads/vockey.pem ~/.ssh/vockey.pem
```

4. **Fix the file permissions.** SSH refuses a key that is readable by other users:

```bash
chmod 400 ~/.ssh/vockey.pem
ls -l ~/.ssh/vockey.pem
```

The listing should show `-r--------` (readable by you only).

*If you ever launch in `us-west-2` instead:* `vockey` will not be offered; create a new key pair
there the way a normal AWS account would (RSA, `.pem`), and use that path instead everywhere below.

## A6. Network settings and security group

In **Network settings** click **Edit**, and set:

* **Auto-assign public IP: Enable.** (Without a public IP you cannot reach the server.)
* **Firewall (security groups) > Create security group.** Name: `civicai-sg`. Description:
  `CivicAI API: SSH from my IP, port 8000 for the demo`. (The console may ignore the name and call
  the group `launch-wizard-1`, as happened in this project's deployment. That is only cosmetic: what
  matters are the two inbound rules below.)
* **Inbound security group rules** (exactly two):

| # | Type | Port | Source | Why |
| --- | --- | --- | --- | --- |
| 1 | SSH | 22 | **My IP** (the console fills in your current address) | Only your computer can log in. |
| 2 | Custom TCP | 8000 | **Anywhere-IPv4** (`0.0.0.0/0`); the console shows a warning, that is expected | Lets you, Postman and the grader call the API from any computer |

Remove any other rule the wizard adds (no HTTP 80, no HTTPS 443, no "All traffic"). The default outbound
rule (everything allowed) stays: the server needs it to download packages.

**Why an open port 8000 is a demo trade-off.** Anyone on the Internet who knows the address can call
the API. There is no login and no HTTPS. That is acceptable for a short demo because the API handles
only public 311-style data, has no secrets, validates every input, and logs no precise locations.
**After grading (or when the lab session ends, it is deleted anyway):** EC2 > Security Groups >
`civicai-sg` > *Edit inbound rules* > delete the port 8000 rule, if you still have time left in the
session and want to tidy up.

*Two warnings about rule 1:* "My IP" is the address of the network you are on right now. If your
Wi-Fi changes your address, ssh will time out: edit the rule and choose *My IP* again. Some campus
networks block port 22 altogether; try a phone hotspot, or use **EC2 Instance Connect** (console >
select instance > *Connect*) as a browser-based fallback that does not need port 22 from your laptop.

## A7. Storage

Leave the default (**8 GiB, gp3**). It is enough (system about 3 GB, Python packages about 1.5 GB)
and is well inside the sandbox's 35 GiB cap. Leave *Delete on termination* as it is (yes).

## A8. Launch

Leave *Advanced details* alone. Check the **Summary** on the right: 1 instance, t3.micro, Ubuntu
24.04. Click **Launch instance**. Open the instance list (**View all instances**). Wait 1 to 2 minutes
until *Instance state* is **Running** and *Status check* is **2/2 checks passed**.

## A9. Write down the public address

Select the instance. On the **Details** tab copy **Public IPv4 address** (for example `3.88.x.x`;
not the *Private* one). Your public address is fine to show in screenshots. **It changes every time
the instance is stopped and started**, so check it again at the start of every sitting.

## A10. A fixed address (Elastic IP): skip it

Not worth doing here: the sandbox resets completely when the session ends anyway, so there is nothing
to keep a "fixed" address for across sessions. Use the automatic public IP and re-copy it each time
(A9).

## A11. Pausing and finishing

* **Short break within the same lab session:** select the instance > **Instance state > Stop
  instance**; later **Instance state > Start instance**, then re-read the new public address (A9).
* **Before the lab's own session timer runs out:** click **Start Lab** again on the course page if
  you need more time — do this instead of letting it hit zero.
* **Done for good (after grading):** either let the session expire naturally, or tidy up first by
  terminating the instance and deleting the port 8000 rule if you prefer a clean state.

---

# PART B: commands

Everything in **B0 to B3** you type in **Terminal on your Mac**. From **B4** on you type on the
**server** (the prompt shows `ubuntu@ip-...:~$`). A line that starts with `#` is a comment: do not
type it.

## B0. Set up your Terminal window (once per window)

```bash
cd "/Users/macbookpro/Desktop/class 2026/cloud ML/CLD375-CivicAI"
export EC2_IP="PASTE-THE-PUBLIC-IPV4-ADDRESS-HERE"
export KEY="$HOME/.ssh/vockey.pem"
source .venv/bin/activate          # so that `python` below is the project's Python, not the system one
```

## B1. Can you reach the server?

```bash
ssh -i "$KEY" ubuntu@$EC2_IP
```

The first time, ssh asks *"Are you sure you want to continue connecting?"* Type `yes`. You should see
the Ubuntu welcome text and a prompt `ubuntu@ip-...:~$`. Type `exit` to come back. If it fails, go to
the troubleshooting table (section C).

## B2. Check the files on your laptop

```bash
python -m pytest -q                    # 70 of 71 pass on this Mac; see the note below
```

On a Mac whose `.venv` runs Python 3.12, `test_health_reports_a_loaded_model` fails locally because the
API reports that Python differs from the 3.10.10 recorded in `models/model_meta.json`. That one failure
is expected here; every other test must pass. On the server (Python 3.10) the same check passes.

## B3. Copy the files to the server

The project's `deploy/copy_to_ec2.ps1` script is **PowerShell-only and will not run on macOS**. Use
these manual commands instead — they copy exactly the same 11 files the script would.

First create the folders on the server:

```bash
ssh -i "$KEY" ubuntu@$EC2_IP "mkdir -p ~/civicai/app ~/civicai/src ~/civicai/models ~/civicai/deploy"
```

Then copy each group (run from the project root):

```bash
scp -i "$KEY" app/__init__.py app/main.py app/predictor.py app/schemas.py ubuntu@$EC2_IP:~/civicai/app/
scp -i "$KEY" src/__init__.py src/features.py src/preprocessing.py ubuntu@$EC2_IP:~/civicai/src/
scp -i "$KEY" models/model.joblib models/model_meta.json ubuntu@$EC2_IP:~/civicai/models/
scp -i "$KEY" requirements-api.txt ubuntu@$EC2_IP:~/civicai/
scp -i "$KEY" deploy/civicai.service ubuntu@$EC2_IP:~/civicai/deploy/
```

**Never copy:** `data/`, `notebooks/`, `reports/`, `tests/`, `docs/`, the `.git` folder, `venv/`,
`logs/`, any `.pem`/`.key` file, any `.env` file.

Then check what arrived and that the model is identical to your local copy:

```bash
ssh -i "$KEY" ubuntu@$EC2_IP "cd ~/civicai && ls -l app src models deploy requirements-api.txt && sha256sum models/model.joblib"
shasum -a 256 models/model.joblib
```

Compare the SHA-256 printed by both commands — they must match exactly. (The hash is also recorded in
`models/model_meta.json`'s `sha256` field, as a third way to confirm.)

## B4. Log in to the server

```bash
ssh -i "$KEY" ubuntu@$EC2_IP
```

From here, every command is typed **on the server**.

## B5. Update Ubuntu and install Python 3.10

This instance runs Ubuntu 24.04, whose system Python is 3.12. The model needs 3.10, so install it
alongside the system one from the `deadsnakes` PPA (a well-known, widely used source for extra Python
versions on Ubuntu):

```bash
sudo apt update
sudo apt -y upgrade
sudo apt -y install software-properties-common
sudo add-apt-repository -y ppa:deadsnakes/ppa
sudo apt update
sudo apt -y install python3.10 python3.10-venv python3-pip
python3.10 --version
```

The last line must print **Python 3.10.x**. If a purple screen titled *Daemons using outdated
libraries* appears, press Enter to accept the default. (The system `python3` command still points to
3.12 — that's fine, we only use `python3.10` for this project's virtual environment, next.)

## B6. Create the virtual environment and install the packages

```bash
cd ~/civicai
python3.10 -m venv venv
./venv/bin/pip install --upgrade pip
./venv/bin/pip install --no-cache-dir -r requirements-api.txt
```

This takes a few minutes (the XGBoost download is large). Then check that the versions are the ones
the model was built with:

```bash
./venv/bin/python -c "import sklearn, xgboost, pandas, numpy, joblib, fastapi, uvicorn, pydantic; print('scikit-learn', sklearn.__version__, '| xgboost', xgboost.__version__, '| pandas', pandas.__version__, '| numpy', numpy.__version__, '| joblib', joblib.__version__)"
python3 -c "import json; print(json.load(open('models/model_meta.json'))['versions'])"
```

The two lines must show the same scikit-learn (1.7.2), xgboost (3.2.0), pandas, numpy and joblib
versions.

## B7. First test, in the foreground

```bash
cd ~/civicai
./venv/bin/python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

You should see lines like `Installed Python and library versions match`, `Model 3.0 loaded`, and
`Uvicorn running on http://0.0.0.0:8000`. Leave this window as it is. In a **second Terminal tab/window
on your Mac** (run B0 again there), test:

```bash
curl -s "http://$EC2_IP:8000/health" | python3 -m json.tool
```

You should get `"status": "ok"`, `"model_loaded": true`, `"model_version": "3.0"`. Also open
`http://<your-public-ip>:8000/docs` in a browser. Then go back to the server window and press
**Ctrl+C** to stop uvicorn. (A program started this way stops when you close the window: that is why
B9 exists.)

## B8. Optional: look at the log without the service

Nothing to do here. The API writes `~/civicai/logs/predictions.jsonl` (no coordinates, ZIP codes or
descriptions are logged) and the console messages go to the journal (step B9).

## B9. Install the service so the API runs by itself

```bash
sudo cp ~/civicai/deploy/civicai.service /etc/systemd/system/civicai.service
sudo systemctl daemon-reload
sudo systemctl enable --now civicai
systemctl status civicai --no-pager
```

* `daemon-reload` makes systemd read the new file; `enable` makes it start at every boot; `--now`
  also starts it right now.
* The status must say **active (running)** and **enabled**.
* Look at the log: `journalctl -u civicai -n 40 --no-pager`. Follow it live (Ctrl+C to leave):
  `journalctl -u civicai -f`
* Check from the server itself: `curl -s localhost:8000/health`

If the unit's paths do not match your folders, edit it with `sudo nano /etc/systemd/system/civicai.service`
and run `sudo systemctl daemon-reload && sudo systemctl restart civicai`.

## B10. Run the smoke test from your laptop

```bash
python deploy/smoke_test.py "http://$EC2_IP:8000"
```

It prints a table of PASS/FAIL lines: health, model info, the five valid requests (each probability
must equal the saved value to 6 decimals), the three invalid requests (each must give 422 naming the
field), and the `/docs` page. The last line must say **RESULT: PASS**.

## B11. Reboot test (the service must come back by itself)

On the server:

```bash
sudo reboot
```

The connection closes. Wait about 60 to 90 seconds, log in again (B4) and run:

```bash
uptime -p
systemctl status civicai --no-pager
curl -s localhost:8000/health
```

`uptime -p` should say the server has been up for a minute or two, and the service should be **active
(running)** although you did not start it. (After a reboot the public address stays the same; only
stop/start changes it.)

## B12. Updating the model later

1. On the laptop: build or choose the new model, run `python -m pytest -q`.
2. *(optional safety copy)* on the server: `cp ~/civicai/models/model.joblib ~/civicai/models/model.joblib.bak`
3. On the laptop: repeat the `scp` commands in B3 for `models/model.joblib` and `models/model_meta.json`, then re-check the SHA-256.
4. If `requirements-api.txt` changed: on the server `cd ~/civicai && ./venv/bin/pip install -r requirements-api.txt`.
5. On the server: `sudo systemctl restart civicai`, then `journalctl -u civicai -n 20 --no-pager`.
6. On the laptop: `python deploy/smoke_test.py "http://$EC2_IP:8000"`.

The API loads the model only when it starts, so **the restart is required**. To go back to the old
model, copy the `.bak` file back to `model.joblib` (and the old `model_meta.json`), then restart.

## B13. When you are finished

Within the session, Stop the instance between sittings if you like. The real deadline is the **lab
session timer** — click **Start Lab** again before it reaches 0:00 if you still need the instance;
once it does reach zero, the instance, key and everything else are gone regardless.

---

# C. Troubleshooting

| Symptom | Most likely cause | What to do |
| --- | --- | --- |
| `ssh: connect to host ... Connection timed out` (or `Operation timed out`) | The instance is stopped; or the **IP changed** after a stop/start; or the security group's port 22 rule is for an old "My IP"; or your network blocks port 22 | In the console check *Instance state = Running* and copy the **current** public IPv4 (A9). Open `civicai-sg` > inbound rules > edit rule 1 > choose *My IP* again. Try a phone hotspot. As a test, console > *Connect* > *EC2 Instance Connect* opens a browser terminal |
| `Permission denied (publickey)` | Wrong user (it must be `ubuntu`); wrong key file (not `vockey.pem`); typo in `$KEY` | Use `ubuntu@...`. Check `ls -l "$KEY"`. Run `ssh -v -i "$KEY" ubuntu@$EC2_IP` and read the last lines |
| `WARNING: UNPROTECTED PRIVATE KEY FILE!` / `bad permissions` | Other users can read the `.pem` | `chmod 400 ~/.ssh/vockey.pem` |
| `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!` | A new instance got an address that an old one used | `ssh-keygen -R $EC2_IP`, then connect again |
| `scp`: `No such file or directory`, or `Permission denied` | The folders on the server were not created; wrong user | Run the `mkdir -p` command from B3 first |
| `ModuleNotFoundError: No module named 'fastapi'` (or `pandas`, `xgboost`...) | The system Python was used, not the virtual environment; or `pip install` did not finish | Always use `./venv/bin/python`. Repeat `./venv/bin/pip install -r requirements-api.txt` and read its last lines |
| `ModuleNotFoundError: No module named 'src'` | uvicorn was started from the wrong folder, or `src/` was not copied | `cd ~/civicai` first; check `ls ~/civicai/src` shows `__init__.py features.py preprocessing.py` |
| `/health` shows `versions_match_model_meta: false`, or the journal says `VERSION MISMATCH` | The venv was built with the wrong Python (3.12 instead of 3.10), or packages are not the pinned versions (scikit-learn **must be 1.7.2**) | Check `./venv/bin/python --version` says 3.10.x — if not, delete `venv/` and redo B6 with `python3.10 -m venv venv`. Reinstall with `pip install -r requirements-api.txt` |
| `Killed` during `pip install` | Out of memory on the 1 GiB server | Add 1 GB of swap: `sudo fallocate -l 1G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile`, then run pip again |
| The API answers **503** ("The prediction model is not loaded") and `/health` says `unavailable` | The model file is missing, in another place, damaged, or built for other library versions | `journalctl -u civicai -n 50 --no-pager` shows the reason. `ls -l ~/civicai/models` must list `model.joblib` and `model_meta.json`. Compare `sha256sum ~/civicai/models/model.joblib` with the SHA-256 in `model_meta.json`. If the path differs from `Environment=CIVICAI_MODEL_PATH=` in the unit, fix it, `sudo systemctl daemon-reload`, `sudo systemctl restart civicai` |
| `curl http://localhost:8000/health` works on the server but the laptop gets no answer | Security group has no rule for port 8000; you used `https://` instead of `http://`; a network firewall blocks port 8000 | Check rule 2 of `civicai-sg`. Use `http://<ip>:8000`. Try a phone hotspot |
| `[Errno 98] Address already in use` / `error while attempting to bind` | The foreground uvicorn from B7 (or another copy) is still using port 8000 | `sudo ss -ltnp \| grep 8000` shows who. Stop it (Ctrl+C in that window, or `sudo systemctl stop civicai`), then start only one |
| `systemctl status civicai` shows `failed`, `start request repeated too quickly`, or the service keeps restarting (flapping) | The program crashes at start; the unit allows 5 failures in 2 minutes and then stops trying | `journalctl -u civicai -n 50 --no-pager` shows the error (wrong path, missing module, model problem). Fix it, then `sudo systemctl reset-failed civicai` and `sudo systemctl restart civicai` |
| `status=203/EXEC` in the status output | `ExecStart` points to a file that does not exist (no virtual environment), **or** the unit file has Windows line endings | `ls ~/civicai/venv/bin/python` must exist (redo B6). Run `cat -A /etc/systemd/system/civicai.service \| head -3`: if the lines end in `^M`, the file is in Windows format; on the Mac fix it with `sed -i '' 's/\r$//' deploy/civicai.service`, copy it again and repeat B9 |
| `apt` or `pip` cannot download anything | The instance has no public IP, or outbound traffic was removed | Instance details must show a public IPv4 address; outbound rule must allow all traffic |
| Valid requests answer 200 but the probabilities differ from the smoke test | Different model or different library versions on the server | Compare the SHA-256 (B3); compare versions (B6) |
| Everything worked yesterday, now nothing answers, or the instance is gone entirely | If only the instance is missing: it was stopped and started, the **public IP changed** (copy the new address, A9). If the whole account looks empty: the **lab session expired** and the sandbox wiped everything — start the lab again and redo Part A |
| EC2 console shows an access/permission error for a service, or for a Region other than us-east-1/us-west-2 | The sandbox restricts services and regions (see Section 0) | Stay in `us-east-1`; only use the services and instance sizes listed in the lab's Readme |
