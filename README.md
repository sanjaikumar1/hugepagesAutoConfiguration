# 🚀 Oracle HugePages Auto-Configuration Tool

## 📌 Overview

A production-ready Bash script to automatically configure Linux HugePages for Oracle Databases.

This tool eliminates manual calculations and ensures optimal HugePages configuration based on actual Oracle SGA usage.

---

## ⚙️ Key Features

✔ Automatically detects Oracle SGA size
✔ Calculates optimal HugePages (with safety buffer)
✔ Supports multiple Oracle instances
✔ Dry-run mode for safe preview
✔ Auto mode for unattended execution
✔ Creates full system backup before changes
✔ Generates post-configuration verification script
✔ Built-in rollback capability
✔ Production-tested across enterprise environments

---

## 🧠 Supported Environments

* Oracle Versions: 11g, 12c, 18c, 19c, 21c, 23ai
* OS:

  * RHEL / Oracle Linux / CentOS (6/7/8/9)
  * Ubuntu
  * SUSE Linux

---

## 📥 Installation

### 1. Download the Script

```bash
wget https://github.com/sanjaikumar1/hugepagesAutoConfiguration/hugepages_config_script.sh
```

OR clone:

```bash
git clone https://github.com/sanjaikumar1/hugepagesAutoConfiguration.git
cd oracle-hugepages-config
```

---

### 2. Make Script Executable

```bash
chmod +x hugepages_config_script.sh
```

---

## 🚀 Usage

### 🔍 Dry Run (Recommended First Step)

```bash
sudo ./hugepages_config_script.sh --dry-run
```

👉 Shows:

* Current HugePages configuration
* Oracle SGA details
* Recommended HugePages

---

### ⚙️ Interactive Mode

```bash
sudo ./hugepages_config_script.sh
```

👉 Prompts before applying changes

---

### ⚡ Auto Mode (No Prompts)

```bash
sudo ./hugepages_config_script.sh --auto
```

---

## 🔄 What the Script Does

1. Validates root access
2. Detects running Oracle instances
3. Calculates total SGA usage
4. Computes required HugePages (+5% buffer)
5. Backs up:

   * `/etc/sysctl.conf`
   * `/proc/meminfo`
6. Updates HugePages configuration
7. Applies settings dynamically
8. Generates verification script

---

## 📊 Post-Configuration Steps

### 1. Restart Oracle Database

```sql
shutdown immediate;
startup;
```

---

### 2. Validate

```bash
grep Huge /proc/meminfo
```

---

## 🔙 Rollback Procedure

If any issue occurs:

```bash
cp /root/hugepages_backup_*/sysctl.conf.backup /etc/sysctl.conf
sysctl -p
```

Then restart Oracle.

---

## ⚠️ Important Notes

* Oracle must be **running** before execution
* Script must be run as **root**
* HugePages take effect **only after Oracle restart**
* Ensure:

```sql
SHOW PARAMETER use_large_pages;
```

---

## 📈 Benefits

* 5–15% CPU performance improvement
* Reduced memory fragmentation
* Eliminates swap usage risk
* Stable Oracle memory allocation

---

## 🛠 Troubleshooting

| Issue              | Solution                     |
| ------------------ | ---------------------------- |
| No Oracle detected | Start DB and rerun           |
| HugePages not used | Check `use_large_pages=TRUE` |
| Incorrect values   | Re-run script in dry mode    |

---

## 📌 Example Output

* Detects SGA per instance
* Calculates HugePages
* Shows recommendation vs current config

---

## 👨‍💻 Author

Sanjai Kumar
Oracle DBA | Performance Architect | Cloud & Database Specialist

---

## 🔗 GitHub

https://github.com/sanjaikumar1/Oracle-Memory-Calculator

---

## 🚀 Future Enhancements

* Integration with Oracle AWR reports
* Automatic alert log validation
* Grafana dashboard integration
* Multi-node RAC support

---

## ⭐ Support

If you find this useful, please ⭐ the repository and share!
