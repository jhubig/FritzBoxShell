<!---
[![start with why](https://img.shields.io/badge/start%20with-why%3F-brightgreen.svg?style=flat)](http://www.ted.com/talks/simon_sinek_how_great_leaders_inspire_action)
--->
[![GitHub release](https://img.shields.io/github/release/jhubig/FritzBoxShell/all.svg?maxAge=1)](https://GitHub.com/jhubig/FritzBoxShell/releases/)
[![GitHub tag](https://img.shields.io/github/tag/jhubig/FritzBoxShell.svg)](https://GitHub.com/jhubig/FritzBoxShell/tags/)
[![made-with-bash](https://img.shields.io/badge/Made%20with-Bash-1f425f.svg)](https://www.gnu.org/software/bash/)
[![GitHub license](https://img.shields.io/github/license/jhubig/FritzBoxShell.svg)](https://github.com/jhubig/FritzBoxShell/blob/master/LICENSE)
[![GitHub issues](https://img.shields.io/github/issues/jhubig/FritzBoxShell.svg)](https://GitHub.com/jhubig/FritzBoxShell/issues/)
[![GitHub issues-closed](https://img.shields.io/github/issues-closed/jhubig/FritzBoxShell.svg)](https://GitHub.com/jhubig/FritzBoxShell/issues?q=is%3Aissue+is%3Aclosed)
[![contributions welcome](https://img.shields.io/badge/contributions-welcome-brightgreen.svg?style=flat)](https://github.com/jhubig/FritzBoxShell/issues)
[![GitHub contributors](https://img.shields.io/github/contributors/jhubig/FritzBoxShell.svg)](https://GitHub.com/jhubig/FritzBoxShell/graphs/contributors/)
[![Github All Releases](https://img.shields.io/github/downloads/jhubig/FritzBoxShell/total.svg)](https://github.com/jhubig/FritzBoxShell)
[![Github All Releases](https://img.shields.io/github/watchers/jhubig/FritzBoxShell?style=social)](https://github.com/jhubig/FritzBoxShell)

# FritzBoxShell

![AVM_FRITZ_Labor_FRITZBox_7490-min.jpg](img/AVM_FRITZ_Labor_FRITZBox_7490-min.jpg?raw=true "AVM_FRITZ_Labor_FRITZBox_7490-min.jpg")

(Image credit: https://avm.de/presse/pressefotos/?q=7490)

## Introduction

The script allows you to control/check your FritzBox from the terminal with a shell script. It is planned to add more functions in the future.
The shell script uses cURL to create an SOAP request based on the TR-064 protocol to talk to the AVM Fritz!Box and AVM Fritz!Repeater.

To change state of the LEDs in front of the Fritz!Box or activate the keylock (buttons on the can be activated or deactivated) the TR-064 protocol does not offer the possibility. Therefore the AHA-HTTP-Interface is used. This only works from firmware version `7.10` and upwards.

Please raise an issue with your function you would like to add.

## Table of Contents

**Getting started**

- [Installation](#installation)
- [Saving username and password](#saving-username-and-password)
- [Arguments and environment variables](#arguments-and-environment-variables)
- [Testing your device](#testing-your-device)

**[Actions](#actions)**

- [WiFi](#wifi)
- [Devices and filter profiles](#devices-and-filter-profiles)
- [Internet and LAN](#internet-and-lan)
- [VPN](#vpn)
- [Telephony](#telephony)
- [LEDs and buttons](#leds-and-buttons)
- [Statistics and event log](#statistics-and-event-log)
- [System and backup](#system-and-backup)
- [Script](#script)

**Details**

- [WiFi channel width](#wifi-channel-width-support)
- [Overview of connected WiFi clients](#overview-of-connected-wifi-clients)
- [Device management and profiles](#device-management-and-profile-features)
  - [Sorting and output as CSV or JSON](#sorting-and-output-as-csv-or-json)
- [Backup of the configuration](#backup-of-the-configuration)

**More**

- [Notes](#notes)
- [External links](#external-links)
- [Donate](#donate)

## Installation

Head over to the Wiki pages to get all the information: https://github.com/jhubig/FritzBoxShell/wiki/Installation,-Configuration-&-First-test

In short, the following packages need to be installed on your machine:

```
sudo apt-get install curl wget jq xmlstarlet
```

## Saving username and password

```
./fritzBoxShell.sh SETCREDENTIALS            # Fritz!Box
./fritzBoxShell.sh SETCREDENTIALS Repeater   # Fritz!Repeater
./fritzBoxShell.sh DELETECREDENTIALS         # Delete them again (Box or Repeater)
```

The credentials are saved outside of the script folder, so they are never committed to git:

* macOS: login keychain
* Linux: Secret Service, e.g. GNOME Keyring (`sudo apt-get install libsecret-tools`)
* Without a keychain: `~/.config/fritzBoxShell/credentials`. This file is **not encrypted**, but only readable by your user.

A keychain is often locked or not available in SSH sessions, cron jobs or services (e.g. iOS Shortcuts via SSH, telegraf). Use the file there: `./fritzBoxShell.sh SETCREDENTIALS Box FILE`. Run the command as the same user which runs the script.

Username and password in `fritzBoxShellConfig.sh` are still supported, so existing setups keep working. Saved credentials take precedence over this file. It is not recommended for passwords, because they are stored in clear text and the file is tracked by git. All other settings (IP addresses, backup folder and filename) are still configured there.

## Arguments and environment variables

You can use variables or arguments. However, arguments are visible in the process list and are therefore not recommended for passwords.

If these arguments or environment variables are not set, then the saved credentials (see above) and finally the values from the fritzBoxShellConfig.sh are used.

Here an example (This will enable the 2.4 Ghz network on the box with the following IP):

`./fritzBoxShell.sh --boxip 192.168.178.1 --boxuser foo --boxpw baa WLAN_2G 1`

| Environment | Argument | Description |
|---|---|---|
| BoxIP | --boxip | IP or DNS of FritzBox |
| BoxUSER | --boxuser | Username |
| BoxPW | --boxpw | Login password for user. |
| RepeaterIP | --repeaterip | IP or DNS of FritzRepeater |
| RepeaterUSER | --repeateruser | Usually on Fritz!Repeater no User is existing. Can be left empty. |
| RepeaterPW | --repeaterpw | Password for user. |
| backupConfFolder | --backupconffolder | Folder in which the backup is stored in case you create a backup of the FritzBox conf (see BACKUP param). The folder must exist and the value must end with `/`, e.g. `./bak/`. |
| backupConfFilename | --backupconffilename | Name for the backup of the FritzBox conf (see BACKUP param), without `.export`. Date and time are always put in front of it: `--backupconffilename "192.168.178.1"` results in `20261003_131432_192.168.178.1.export`. |

## Testing your device

If you want to check out if your AVM device actually works with this script, you can do so by executing `fritzBoxShellTest.sh`. It prints for (almost) every Service/Action pair if they delivered data when called.

Authentication is handled exactly as described for `fritzBoxShell.sh`.

The result is a list written to the console containing the names of the checked service and actions followed by the result of the check. Finally, the device type and firmware version are printed (of course only if this functionality was accessible!).

As an example - the result for my Fritz!Box:

```
WLAN_2G STATISTICS  yes
WLAN_2G STATE       yes
WLAN_5G STATISTICS  yes
WLAN_5G STATE       yes
WLAN STATE          yes
LAN STATE           yes
DSL STATE           no
WAN STATE           yes
LINK STATE          no
IGDWAN STATE        yes
IGDDSL STATE        yes
IGDIP STATE         yes
NewModelName        FRITZ!Box 6490 Cable (kdg)
NewSoftwareVersion  141.06.87
```

## Actions

All actions are called with `./fritzBoxShell.sh <Action> <Parameter>`, e.g. `./fritzBoxShell.sh WLAN_2G STATE`.

### WiFi

See also: [Overview of connected WiFi clients](#overview-of-connected-wifi-clients) and [WiFi channel width](#wifi-channel-width-support)

| Action | Parameter | Description |
| --- | --- | --- |
| WLAN_2G | 0 or 1 or STATE | Switching ON, OFF or checking the state of the 2,4 Ghz WiFi |
| WLAN_2G  | STATISTICS | Statistics for the 2,4 Ghz WiFi including the channel width in MHz |
| WLAN_2G | QRCODE | Show a qr code to connect to the 2,4 Ghz WiFi |
| WLAN_2G | CHANGECH and \<channel> | Change channel of the 2,4 Ghz WiFi to optional \<channel> (random if absent) |
| WLAN_5G | 0 or 1 or STATE | Switching ON, OFF or checking the state of the 5 Ghz WiFi |
| WLAN_5G  | STATISTICS | Statistics for the 5 Ghz WiFi including the channel width in MHz |
| WLAN_5G | QRCODE | Show a qr code to connect to the 5 Ghz WiFi |
| WLAN_5G | CHANGECH and \<channel> | Change channel of the 5 Ghz WiFi to optional \<channel> (random if absent) |
| WLAN_GUEST | 0 or 1 or STATE | Switching ON, OFF or checking the state of the Guest WiFi |
| WLAN_GUEST | STATISTICS | Statistics for the Guest WiFi easily digestible by telegraf |
| WLAN_GUEST | QRCODE | Show a qr code to connect to the Guest WiFi |
| WLAN | 0 or 1 or STATE | Switching ON, OFF or checking the state of the 2,4Ghz and 5 Ghz WiFi |
| WLAN | QRCODE | Show a qr code to connect to the 2,4 and 5 Ghz and Guest WiFi |
| WLAN | CHANGECH and \<channel> | Change channel of the 2,4 and 5 Ghz WiFi to optional \<channel> |
| WLAN | CLIENTS | Connected WiFi clients with signal strength, speed and channel width (also for WLAN_2G, WLAN_5G, WLAN_5G_CH2 and WLAN_GUEST) |
| WLAN_5G_CH2 | STATISTICS | Statistics for the 2nd channel of the 5 Ghz WiFi easily digestible by telegraf |
| SIGNAL_STRENGTH | 100,50,25,12 or 6 % | Set your signal strength (channel settings will then be set to manual) |
| REPEATER | 0 | Switching OFF the WiFi of the Repeater |

### Devices and filter profiles

See also: [Device management and profiles](#device-management-and-profile-features)

| Action | Parameter | Description |
| --- | --- | --- |
| LISTDEVICES | | List all known devices with name, MAC, IP, device ID and profile info |
| DEVICEPROFILES | | Show devices with their current profile assignments |
| LISTPROFILES | | List available filter profiles for use with SETPROFILE |
| SETPROFILE | \<device> and \<profile> | Put a device (name, MAC, IP or LAN-Dev-ID) into a profile (name or ID) |
| DEVICEBLOCK | \<device_name_or_IP> | Block internet access for a device using TR-064 HostFilter service |
| DEVICEUNBLOCK | \<device_name_or_IP> | Unblock internet access for a device using TR-064 HostFilter service |
| KIDS | userid and true\|false | Block / unblock internet access for certain machine |
| COUNT | \<option> optional -withIP | Counts devices for \<option> (2.4 , 5, ETH, all) + lists optionally the IPs |
| WOL | \<MAC-ADDRESS> | Send a Wake-On-LAN request to an ethernet device |

### Internet and LAN

| Action | Parameter | Description |
| --- | --- | --- |
| WAN | STATE | Statistics for the WAN easily digestible by telegraf |
| WAN | RECONNECT | Ask for a new IP Address from your provider |
| DSL | STATE | Statistics for the DSL easily digestible by telegraf |
| LINK | STATE | Statistics for the WAN DSL LINK easily digestible by telegraf |
| LAN | STATE | Statistics for the LAN easily digestible by telegraf |
| LAN | COUNT | Total number of active devices connected through ethernet. WiFi devices behind an access point that is not part of the Mesh are counted as well, because the Fritz!Box can't distinguish them |
| IGDWAN | STATE | Statistics for the WAN LINK easily digestible by telegraf |
| IGDDSL | STATE | Statistics for the DSL LINK easily digestible by telegraf |
| IGDIP | STATE | Statistics for the DSL IP easily digestible by telegraf |

### VPN

| Action | Parameter | Description |
| --- | --- | --- |
| WIREGUARD_VPN | \<name> and 0 or 1 | Name of your connection in "" (e.g. "Test 1"). 0 (OFF) and 1 (ON) |
| IPSEC_VPN | \<name> and 0 or 1 | Name of your connection in "" (e.g. "Test 1"). 0 (OFF) and 1 (ON) |

### Telephony

| Action | Parameter | Description |
| --- | --- | --- |
| OnTel | GetCallList and \<days> | e.g. OnTel GetCallList 7 for all calls of the last seven days |
| SENDSMS | \<NUMBER> and \<MESSAGE> | ALPHA - NOT TESTED YET |
| TAM | \<index> and GetInfo | e.g. TAM 0 GetInfo (gives info about answering machine) |
| TAM | \<index> and ON or OFF | e.g. TAM 0 ON (switches ON the answering machine) |
| TAM | \<index> and GetMsgs | e.g. TAM 0 GetMsgs (gives XML formatted list of messages) |

### LEDs and buttons

| Action | Parameter | Description |
| --- | --- | --- |
| LED | 0 or 1 | Switching ON (1) or OFF (0) the LEDs in front of the Fritz!Box |
| LED_BRIGHTNESS | 1 or 2 or 3 | Setting the brightness of the LEDs in front of the Fritz!Box |
| KEYLOCK | 0 or 1 | Activate (1) or deactivate (0) the Keylock (buttons de- or activated) |

### Statistics and event log

| Action | Parameter | Description |
| --- | --- | --- |
| MISC_LUA | totalConnectionsWLAN | Number of total connected WLAN clients (incl. full Mesh) |
| MISC_LUA | totalConnectionsWLAN2G | Number of total connected 2,4 Ghz WLAN clients (incl. full Mesh) |
| MISC_LUA | totalConnectionsWLAN5G | Number of total connected 5 Ghz WLAN clients (incl. full Mesh) |
| MISC_LUA | totalConnectionsWLANguest | Number of total connected Guest WLAN clients (incl. full Mesh) |
| MISC_LUA | totalConnectionsLAN | Number of total connected LAN clients (incl. full Mesh) |
| MISC_LUA | ReadLog | Readout of the event log on the console |
| MISC_LUA | ResetLog | Reset the event log	|

### System and backup

See also: [Backup of the configuration](#backup-of-the-configuration)

| Action | Parameter | Description |
| --- | --- | --- |
| DEVICEINFO | STATE | Show information about your Fritz!Box like ModelName, SN, etc. |
| REBOOT | Box or Repeater | Rebooting your Fritz!Box or Fritz!Repeater |
| UPNPMetaData | STATE or \<filename> | Full unformatted output of tr64desc.xml to console or file |
| IGDMetaData | STATE or \<filename> | Full unformatted output of igddesc.xml to console or file |
| BACKUP | \<password> | Save the configuration, \<password> protects the conf file |

### Script

See also: [Saving username and password](#saving-username-and-password)

| Action | Parameter | Description |
| --- | --- | --- |
| SETCREDENTIALS | Box or Repeater, optional FILE | Save username and password in the system keychain (or in a file with FILE) |
| DELETECREDENTIALS | Box or Repeater | Delete the saved username and password |
| VERSION | \<N/A> | Version of the fritzBoxShell.sh |
| ACTIONS | \<N/A> | Loop through all services and actions and make SOAP CALL|

## WiFi Channel Width Support

The script now includes **WiFi channel width information** in WLAN statistics, supporting modern WiFi standards including **WiFi 6 (802.11ax)** and **WiFi 7 (802.11be)** with channel widths up to **320 MHz**.

### Channel Width Features

| Command | Enhanced Output | Supported Widths |
|---------|----------------|------------------|
| `WLAN_2G STATISTICS` | Includes channel width for 2.4 GHz | 20, 40 MHz |
| `WLAN_5G STATISTICS` | Includes channel width for 5 GHz | 20, 40, 80, 160 MHz |
| `WLAN_5G_CH2 STATISTICS` | Includes channel width for the 3rd WLAN of the box (2nd 5 GHz channel or 6 GHz) | 20, 40, 80, 160, 320 MHz |

| Value | Meaning |
|-------|---------|
| `NewChannelWidth`, `NewChannelWidthMHz` | Maximum width set in the box for the current channel. Requires `jq`. |
| `NewChannelWidthInUseMHz` | Widest connection of all devices currently connected to this WLAN. Missing if no device is connected or if FRITZ!OS does not report it. |

### Sample Output with Channel Width

```bash
# Enhanced WLAN statistics now include channel width
./fritzBoxShell.sh WLAN_5G STATISTICS

# Example output:
NewTotalPacketsSent 2310897349
NewTotalPacketsReceived 3406343562
NewTotalAssociations 5
NewChannel 40
NewChannelWidth 160          # Maximum width set in the box
NewChannelWidthMHz 160       # Same value, explicit MHz unit
NewChannelWidthInUseMHz 80   # Widest connection currently in use
NewGHz 5
```

### WiFi Standards Supported

- **WiFi 4 (802.11n)**: Up to 40 MHz channel width
- **WiFi 5 (802.11ac)**: Up to 160 MHz channel width  
- **WiFi 6 (802.11ax)**: Up to 160 MHz channel width
- **WiFi 7 (802.11be)**: Up to 320 MHz channel width

## Overview of connected WiFi clients

`WLAN CLIENTS` lists all WiFi clients connected to the Fritz!Box, the weakest signal first. With `WLAN_2G`, `WLAN_5G`, `WLAN_5G_CH2` or `WLAN_GUEST` only the clients of this WLAN are shown. Requires `jq` and `xmlstarlet`.

```bash
./fritzBoxShell.sh WLAN CLIENTS

# Example output:
Device Name  MAC Address        IP Address      WLAN           Channel  Signal  Speed        Width
----------------------------------------------------------------------------------------------------
Doorbell     AA:BB:CC:DD:EE:01  192.168.178.31  2.4 GHz        7        28 %    43 Mbit/s    20 MHz
Guest-Phone  AA:BB:CC:DD:EE:02  192.168.179.20  2.4 GHz Guest  7        55 %    144 Mbit/s   20 MHz
Laptop       AA:BB:CC:DD:EE:03  192.168.178.40  5 GHz          40       71 %    1152 Mbit/s  160 MHz

Connected WiFi clients: 3
```

- Clients connected to a repeater are not included.
- Values that the FRITZ!OS version does not report are shown as `N/A`.

## Device Management and Profile Features

The script includes enhanced device management capabilities for comprehensive network device discovery and parental control profile management.

### Device Listing Commands

| Command | Description | Example Output |
|---------|-------------|----------------|
| `LISTDEVICES` | Lists all known devices with comprehensive information | Shows device ID, name, MAC, IP, interface type, status, and profile |
| `LISTPROFILES` | Lists available filter profiles for parental controls | Shows profile ID, name and type for use with SETPROFILE |
| `DEVICEPROFILES` | Shows devices with their current profile assignments | Active devices with their profile ID and name |

### Usage Examples

```bash
# List all devices with detailed information
./fritzBoxShell.sh LISTDEVICES

# List available profiles for parental controls
./fritzBoxShell.sh LISTPROFILES

# Show devices with their current profile assignments
./fritzBoxShell.sh DEVICEPROFILES

# Put a device into a profile (device: name, MAC, IP or LAN-Dev-ID - profile: name or ID)
./fritzBoxShell.sh SETPROFILE "iPhone-15-Pro" "Kids-Safe"
./fritzBoxShell.sh SETPROFILE landevice12345 filtprof6398
```

If several devices have the same name, use the LAN-Dev-ID or the MAC address. The former syntax `SETPROFILE <name> <LAN-Dev-ID> <profile>` still works, but the name has to match the device. After the change the script checks if the device really is in the new profile and returns an error otherwise.

### Sample Output

**LISTDEVICES:**
```
No  Device Name    MAC Address        IP Address     Interface  Active  LAN-Dev-ID      Profile
----------------------------------------------------------------------------------------------------
1   iPhone-15-Pro  AA:BB:CC:DD:EE:01  192.168.1.100  802.11     Yes     landevice12345  Standard
2   MacMiniM2Pro   AA:BB:CC:DD:EE:02  192.168.1.101  Ethernet   Yes     landevice12346  Unrestricted
3   Smart-TV       AA:BB:CC:DD:EE:03  192.168.1.102  Ethernet   No      landevice12347  Kids-Safe
```

**LISTPROFILES:**
```
Profile ID    Profile Name  Type
----------------------------------------
filtprof1     Standard      Standard
filtprof2     Guest         Guest
filtprof3     Unrestricted  Unrestricted
filtprof6398  Kids-Safe     Personal
```

### Sorting and output as CSV or JSON

`LISTDEVICES`, `DEVICEPROFILES` and `LISTPROFILES` can be sorted with `-S` (`--sort`) and printed as CSV or JSON with `-O` (`--outputformat`). Both can be combined:

```bash
./fritzBoxShell.sh LISTDEVICES --sort ip
./fritzBoxShell.sh DEVICEPROFILES --sort profile
./fritzBoxShell.sh LISTDEVICES -O csv > devices.csv

# Names of all active devices, sorted by IP address
./fritzBoxShell.sh LISTDEVICES --sort ip -O json | jq -r '.[] | select(.active) | .name'
```

The column names are used for `--sort`, as CSV header and as JSON keys:

| Command | Columns |
|---------|---------|
| `LISTDEVICES` | `index`, `name`, `mac`, `ip`, `interface`, `active`, `device_id`, `profile` |
| `DEVICEPROFILES` | `name`, `mac`, `ip`, `device_id`, `profile_id`, `profile` |
| `LISTPROFILES` | `profile_id`, `profile`, `type` |

How `--sort` works:

- `ip`, `index`, `device_id` and `profile_id` are sorted by their numeric value, e.g. `192.168.178.20` before `192.168.178.100`.
- `active` lists active devices first.
- All other columns are sorted alphabetically, upper and lower case are treated the same.
- Devices with the same value are sorted by name, e.g. within a profile with `--sort profile`.
- Entries without a value (`N/A`) are always listed last.
- Without `--sort` the order of the Fritz!Box is used. `index` (`No` in the table) is the number of the device in this order and doesn't change when sorting.
- Only one column and ascending order are supported. For descending order use JSON: `./fritzBoxShell.sh LISTDEVICES --sort ip -O json | jq 'reverse'` (entries without a value are then listed first).

Notes on the output:

- Values shown as `N/A` in the table are empty in CSV and `null` in JSON.
- No profile is shown for entries without MAC address (VPN connections), because filter profiles don't apply to them.

### Performance

All devices and profiles are read with a few requests, independent of the number of devices. Older FRITZ!OS versions don't include the profile in the device list. In this case one request per device is necessary, which can take some minutes.

## Backup of the configuration

```bash
./fritzBoxShell.sh BACKUP <password>
```

Folder and file name can be changed, see [Arguments and environment variables](#arguments-and-environment-variables). `BACKUP` works with the additional confirmation (2FA) of the FritzBox switched off and switched on.

### Backup with confirmation (2FA)

You have to confirm each backup within 2 minutes: press any button on the FritzBox or dial the displayed code on a connected phone (analog, ISDN or DECT). The script waits for this and then saves the backup. A code from an authenticator app cannot be used here, because the TR-064 interface only offers button and phone.

### Backup without confirmation, e.g. for cron jobs

This only works if 2FA is deactivated, which makes your FritzBox less secure. Newer FRITZ!OS versions may not allow it anymore.

To deactivate it:

1. Save a backup manually in the FritzBox web interface and confirm it.
2. Find the SID of this session. The SID is the session ID of your login; you find it in the developer tools of your browser (network tab) as parameter `sid` of the requests to the FritzBox.
3. Run the following command with this SID:

```bash
curl -d "xhr=1&page=support&twofactor=1&sid=YOUR_SID" http://fritz.box/data.lua
```

## Notes

* Script will only work if device from where the script is called is in the same network (same WiFi, LAN or VPN connection)
* Not possible to switch ON the Fritz!Repeater after it has been switched OFF. This only works on Fritz!Box if still 2,4Ghz or 5Ghz is active or VPN connection to Fritz!Box is established

## External Links

Here you can find more information on TR-064 protocol and the available actions in your Fritz!Box or Fritz!Repeater.

* http://fritz.box:49000/tr64desc.xml
* http://fritz.repeater:49000/tr64desc.xml
* https://wiki.fhem.de/wiki/FRITZBOX#TR-064
* https://avm.de/service/schnittstellen/

AVM, FRITZ!, Fritz!Box and the FRITZ! logo are registered trademarks of AVM GmbH - https://avm.de/

## Donate

<a href="https://paypal.me/jhubig/"><img src="https://github.com/andreostrovsky/donate-with-paypal/blob/master/blue.svg" height="30"></a>  
If you like this project — or just feeling generous, consider buying me a beer. Cheers! :beers:
