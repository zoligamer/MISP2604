Got it. Then let's change direction completely.

You are responsible for the **red-team side of the university SOC demonstration**. Your job is to operate Kali, perform controlled attacks against whatever target the university gives you, and generate activity that the blue team can detect.

You don't need to know the IP addresses today. You need to know:

- Which attacks to perform.
- Which Kali tools to use.
- What commands to execute.
- What each attack should generate.
- What the blue team should see in Wazuh, Shuffle, MISP and DFIR-IRIS.

I'll prepare you for that.

# **1. Your Kali attack toolkit**

These are the tools I'd prepare on Kali before tomorrow.

| Tool     | Purpose                        | Demo                       |
| -------- | ------------------------------ | -------------------------- |
| Nmap     | Network/service reconnaissance | Discover exposed services  |
| Hydra    | Authentication testing         | SSH brute-force simulation |
| Gobuster | Web directory discovery        | Web reconnaissance         |
| Curl     | HTTP requests                  | IOC/network detection      |
| Netcat   | Network connectivity testing   | Network telemetry          |
| Python3  | Host simple test files         | File transfer              |
| SSH      | Authentication testing         | Failed login detection     |

Install the tools:

```
sudo apt update

sudo apt install -y \
nmap \
hydra \
gobuster \
curl \
netcat-openbsd \
python3 \
openssh-client \
wget \
git
```

Check:

```
nmap --version
hydra -h
gobuster version
curl --version
```

Don't worry about installing every possible Kali tool. These are enough for a good SOC demonstration.

# **2. Five attacks/simulations you should know**

These are the five I would prepare for your presentation.

## **Attack 1 — Network reconnaissance**

Easy · Recommended

[What is Nmap?. What is Nmap? What is Nmap? Nmap is a… | by ibrahim atasoy | Medium](https://images.openai.com/static-rsc-4/768q3PZpgzNr89kctBL9ywiJVlLddfOpXUxjQMmeLIMHHnqQwJBrvzqKE7if7j6xB-8vsyJg0QDil6xbVV5Aj5w7ShuZssx-d9YBwtA3tmz5foeHbFtJ6YEsz_MBuEmmONini7XjYFEvUeNFcCKReigngefX73KWVZ1hia6xhto?purpose=inline)

[medium.com](https://medium.com/%40ibo1916a/what-is-nmap-a0aae7f65694?utm_source=chatgpt.com)

**What you're simulating:** An attacker has discovered a target machine and is investigating which services are exposed.

Tool: Nmap.

When the university gives you the target IP, start with:

```
nmap -sn <TARGET_IP>/24
```

Only use `/24` if the university confirms that entire subnet is in scope. Otherwise, scan only the assigned target:

```
nmap -sn <TARGET_IP>
```

Then perform a targeted port scan:

```
nmap -sV -T2 -p 22,80,443 <TARGET_IP>
```

What these options mean:

- `-sV`: Detect service versions.
- `-T2`: Relatively slow scan timing.
- `-p`: Specify ports.
- Target IP: The assigned victim.

**What Wazuh might detect:**

- Network connections to multiple ports.
- Firewall-denied connections.
- Network IDS alerts, if Suricata or another network sensor is installed.

Important: Wazuh alone does not necessarily see every Nmap packet. You need network telemetry or firewall logs for reliable network reconnaissance detection.

**What to tell the professor:**

"We are simulating the reconnaissance phase of an attack. The attacker is identifying exposed services before attempting authentication."

MITRE: `T1046 – Network Service Discovery`.

## **Attack 2 — SSH brute-force simulation**

Best live demonstration

[Attaque Brute Force : Comment Hydra craque les mots de passe ?](https://images.openai.com/static-rsc-4/6SNsA4r3fbHwjLIu6JFMpkkoEM_0rcpjr_CfW8oUnTNU-lSZoC89VNe3ha8-1SDlBZ_3KOuZ4lorreg45OKe4UlJf8_-QpfsAGBCjhprWGC2Ze2OubALAqAutMZYmHZK4pBGTYC_7SYUnMDoMZ-qnM_ItzXg7RqPcN0yHHWgTY4?purpose=inline)

[liora.io](https://liora.io/bruteforce-hydra-tout-savoir?utm_source=chatgpt.com)

**What you're simulating:** An attacker attempts to authenticate to an SSH server using incorrect credentials.

Tool: Hydra.

First, check SSH connectivity:

```
nc -vz <TARGET_IP> 22
```

If the port is open, you can perform controlled authentication testing.

I recommend starting with a small number of deliberately incorrect attempts rather than running a large password list.

For example, use the SSH client:

```
for i in $(seq 1 8); do
  ssh \
    -o BatchMode=yes \
    -o PreferredAuthentications=publickey \
    -o ConnectTimeout=3 \
    socdemo_invalid@<TARGET_IP> true
  sleep 1
done
```

This attempts to authenticate using a deliberately nonexistent lab username.

**What the SOC should see:**

| System    | Expected result           |
| --------- | ------------------------- |
| Ubuntu    | Failed SSH authentication |
| Wazuh     | SSH authentication alert  |
| Shuffle   | Alert received            |
| MISP      | Source IP lookup          |
| DFIR-IRIS | Incident/alert created    |

MITRE: `T1110 – Brute Force`.

Note: These invalid-user attempts are useful for demonstrating authentication detection, but they do not necessarily trigger Wazuh's exact brute-force correlation rule. For that, use repeated failed-password events against a dedicated lab account.

## **Attack 3 — Web reconnaissance**

Good visual demonstration

[Offsec “Dawn” CTF Writeup. Step 1: Reconnaissance | by sabR | Jan, 2026 | Medium](https://images.openai.com/static-rsc-4/njeTtYhNaWiihh5P7jxvZR0rFuOQKdCCVCH5KSIIegQPxy8epV24HKVrsgpnsirTG9vOpsBKnw7zIzrvZwjHrgCpOUZHKaxmyV44ra9JQy0HI_osnJZTJzYErKnY7PV5eAdxxP8qVX3UTasG9Ozxaizm3E5hbsshIsC8m2vEMbI?purpose=inline)

[medium.com](https://medium.com/%40n.fola19/offsec-dawn-ctf-writeup-11efe36b922c?utm_source=chatgpt.com)

**What you're simulating:** An attacker is investigating a web server to discover accessible paths.

Tool: Gobuster.

First, check whether HTTP is available:

```
curl -I http://<TARGET_IP>
```

If the university confirms that a web server is in scope, run:

```
gobuster dir \
-u http://<TARGET_IP> \
-w /usr/share/wordlists/dirb/common.txt \
-t 5
```

This uses a relatively small wordlist and five concurrent threads.

If the wordlist isn't installed:

```
sudo apt install -y dirb
```

**What the SOC should see:**

- Multiple HTTP requests.
- Repeated requests for different paths.
- HTTP 404 responses.
- Potential web-server access-log patterns.

If Wazuh collects Apache or Nginx access logs, this is particularly useful.

MITRE: `T1595.003 – Wordlist Scanning`.

## **Attack 4 — File delivery and integrity monitoring**

Good Wazuh + MISP demo

[Building a Modern File Integrity Monitoring Tool in Python | by FadilAhmad | Jan, 2026 | Medium](https://images.openai.com/static-rsc-4/5AoGI-N_ZKq6A7Mps7y-eo0jWbNaTL3ex8IgcsqOmucw5kwCCy9wkLwEcUBdmi4tZRLBecm0hIMmDVy7nuvHRN1VMuNs1_2hXvmOxPS5UTExxsPgZZaN41FrML5zh1_HAOWzUQwppQMEbNPonKRYIlt6N6AvRN59h19Zplsy1vs?purpose=inline)

[medium.com](https://medium.com/%40fadilahmad4747/building-a-modern-file-integrity-monitoring-tool-in-python-2f278d46e5e9?utm_source=chatgpt.com)

**What you're simulating:** An attacker transfers a file onto a target machine.

You don't need actual malware. A harmless canary is enough.

On Kali:

```
mkdir -p ~/soc-demo
cd ~/soc-demo

echo "UNIVERSITY_SOC_TEST_FILE" > canary.txt

sha256sum canary.txt
```

Host the file:

```
python3 -m http.server 8080
```

On the authorized Ubuntu victim:

```
wget http://<KALI_IP>:8080/canary.txt \
-O /tmp/soc-demo-canary.txt
```

Now you have a file-creation event that Wazuh FIM can potentially detect.

**What the SOC should see:**

1. Network connection from Ubuntu to Kali.
2. HTTP file transfer.
3. New file on Ubuntu.
4. Wazuh FIM event.
5. SHA-256 correlation against MISP, if hash collection is configured.

MITRE: `T1105 – Ingress Tool Transfer`.

## **Attack 5 — Suspicious command execution**

Advanced · Excellent for endpoint telemetry

[How to List Running Processes in Linux | Step-by-step Guide](https://images.openai.com/static-rsc-4/qmPj1DA4fNZCwjUsG5cFvTfgEMUx4rRO0Wpg7LzJwQVVdzDIVAC4o6ta2l6Jr-MCO9Co1XS79SrG4xuIsu7rZE-8T8qNL1cOHAYVIhOsxDRyrl0TOy_aketEmDThFPiyDM84xt440OgbWsqMRro_Brp3bTVp5WkQxwJfeQBO11k?purpose=inline)

[gcore.com](https://gcore.com/learning/how-to-list-running-processes?utm_source=chatgpt.com)

**What you're simulating:** A suspicious shell command is executed on the victim, similar to what might happen after a web application compromise.

For a controlled simulation, execute this locally on the Ubuntu victim:

```
sudo -u www-data sh -c 'id; uname -a; whoami'
```

Then:

```
sudo -u www-data sh -c 'curl -I http://<KALI_IP>:8080/'
```

This creates process and network activity under the web-server account without exploiting the web server.

**What the SOC should see:**

- Process execution.
- Parent/child process relationships, if collected.
- Outbound HTTP activity.
- Potentially suspicious activity associated with the web-server account.

For this, Wazuh needs suitable process auditing or endpoint telemetry. A standard Wazuh installation does not automatically capture every process execution.

MITRE: `T1059 – Command and Scripting Interpreter`.

# **3. Your Kali command cheat sheet**

Save this table for tomorrow.

| Situation                 | Command                                |
| ------------------------- | -------------------------------------- |
| Identify Kali IP          | `ip -br addr`                          |
| Check target reachability | `ping -c 3 TARGET_IP`                  |
| Check SSH                 | `nc -vz TARGET_IP 22`                  |
| Scan selected ports       | `nmap -sV -p 22,80,443 TARGET_IP`      |
| Check web server          | `curl -I http://TARGET_IP`             |
| Enumerate web directories | `gobuster dir -u URL -w WORDLIST -t 5` |
| Start file server         | `python3 -m http.server 8080`          |
| Calculate file hash       | `sha256sum FILE`                       |
| SSH authentication test   | `ssh USER@TARGET_IP`                   |

# **4. How I'd organize your Kali desktop**

For the presentation, open four terminals.

**Terminal 1 — Reconnaissance**

```
nmap -sV -p 22,80,443 <TARGET_IP>
```

**Terminal 2 — Authentication**

```
# Controlled failed SSH attempts
```

**Terminal 3 — File hosting**

```
python3 -m http.server 8080
```

**Terminal 4 — Connectivity**

```
nc -vz <TARGET_IP> 22
```

Keep the Wazuh, Shuffle, MISP and DFIR-IRIS dashboards open in your browser.

# **5. What to do when they give you the target tomorrow**

Follow this order:

1. Ask which IP addresses and ports are explicitly in scope.
2. Confirm whether Kali and the victim are on VLAN 40.
3. Check connectivity.
4. Perform limited reconnaissance.
5. Identify which services are available.
6. Select the corresponding simulation.
7. Execute it.
8. Give the blue team time to investigate and respond.

Don't assume that every service is authorized just because it is reachable.

# **6. My recommendation: learn these three first**

If I were in your position, I would spend tonight learning these:

[4. Information Gathering | Kali Linux Cookbook](https://images.openai.com/static-rsc-4/57pjEMHOO3e4k3zOYlpjMLsXcP6iYIdaAQb1s804wKHQf-hgVCZvegieORPc-cN4exn6u5hi9nAfrr59CWHjacyU9KRVhSFLuHt3dacY6qzlFOfxEHZNMaqC6_89VP-ATtB0o8sZn9RC1vOCtZcx47pOQCrmSsMTYSi_LHM1gcU?purpose=inline)

**1. Nmap**

Know how to discover exposed services and interpret results.

Priority 1

[Windows Command Line — TryHackMe Walkthrough | by Sunjid Ahmed Siyem | Mar, 2026 | Medium](https://images.openai.com/static-rsc-4/G5g5Zj8c1lclycaFQi4FuiSdKpy6UmIokIFuCF0-a3pIUZnFo4PLe9Ew0VLN7mLlrnek6G0gMyAa55zExRyJGJMAEG4erid8lsRTXjEYlgbPoEurbEodLAizojAGGjIyMy41dOakx5jbgbthDmEBPpc9WRsrvmZcMJMMCUK0JCU?purpose=inline)

**2. SSH authentication testing**

Understand failed logins, SSH logs and Wazuh detections.

Priority 2

[HTB Academy — Getting Started — Knowledge Check (Проверка знаний) / Хабр](https://images.openai.com/static-rsc-4/7jICOvBPX-lsH5zS0TGYcnLdqg6TTF4H7zg6-4KXRzRM4YV0B0uXRnu3BGCn89LBkRXbFGUZMXkd19Ywr47Fwj7frnAvSZJ6UeFACqze5Tb-WlHvS-fLEuHWtCmNgBX7YpEaO_FbCxHs1PikybvSiC1w6P4jcxCEBH0kxIoSRiQ?purpose=inline)

**3. Gobuster**

Understand web reconnaissance and HTTP logs.

Priority 3

**One last thing:** You don't need to become a professional penetration tester overnight. You need to understand what each simulation does, what evidence it generates, and how to explain the resulting SOC response.

That is exactly what your role in this university demonstration requires.
