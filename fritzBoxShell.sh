#!/bin/bash
# shellcheck disable=SC1090,SC2154

#************************************************************#
#** Autor: Johannes Hubig <johannes.hubig@gmail.com>       **#
#** Autor: Jürgen Key https://elbosso.github.io/index.html **#
#************************************************************#

# The following script should work from FritzOS 6.0 on-
# wards.
#
# Protokoll TR-064 was used to control the Fritz!Box and
# Fritz!Repeater. For sure not all commands are
# available on Fritz!Repeater.
# Additional info and documentation can be found here:

# http://fritz.box:49000/tr64desc.xml
# https://wiki.fhem.de/wiki/FRITZBOX#TR-064
# https://avm.de/service/schnittstellen/

# AVM, FRITZ!, Fritz!Box and the FRITZ! logo are registered trademarks of AVM GmbH - https://avm.de/


version=1.2.0

dir=$(dirname "$0")

DIRECTORY=$(cd "$dir" && pwd)
# Optional: without this file only arguments, environment variables and fritzBoxShellConfig.sh are used
if [ -f "$DIRECTORY/fritzBoxShellCredentials.sh" ]; then
  source "$DIRECTORY/fritzBoxShellCredentials.sh"
  loadCredentials
fi
# Fills everything which is still empty
source "$DIRECTORY/fritzBoxShellConfig.sh"

cd "$(dirname "$0")"

#******************************************************#
#*********************** SCRIPT ***********************#
#******************************************************#

# Parsing arguments
# Example:
# ./fritzBoxShell.sh --boxip 192.168.178.1 --boxuser foo --boxpw baa WLAN_2G 1
POSITIONAL=()
SortBy=""
while [[ $# -gt 0 ]]; do
  key="$1"

  case $key in
		--boxip)
    BoxIP="$2"
    shift ; shift
    ;;
		--boxuser)
    BoxUSER="$2"
    shift ; shift
    ;;
		--boxpw)
    BoxPW="$2"
    shift ; shift
    ;;
		--repeaterip)
    RepeaterIP="$2"
    shift ; shift
    ;;
		--repeateruser)
    RepeaterUSER="$2"
    shift ; shift
    ;;
		--repeaterpw)
    RepeaterPW="$2"
    shift ; shift
    ;;
    -O|--outputformat)
    OutputFormat="$2"
    shift ; shift
    ;;
    -F|--outputfilter)
    OutputFilter="$2"
    shift ; shift
    ;;
    -S|--sort)
    SortBy="${2:-(empty)}"
    shift ; shift
    ;;
    	--backupconffolder)
    backupConfFolder="$2"
    shift ; shift
    ;;
    	--backupconffilename)
    backupConfFilename="$2"
    shift ; shift
    ;;
		*)    # unknown option
    POSITIONAL+=("$1") # save it in an array for later
    shift # past argument
    ;;
  esac
done

set -- "${POSITIONAL[@]}" # restore positional parameters

# Columns of the lists. These names are used for --sort, as CSV header and as JSON keys.
listColumns() {
  case "$1" in
    LISTDEVICES) echo "index name mac ip interface active device_id profile" ;;
    DEVICEPROFILES) echo "name mac ip device_id profile_id profile" ;;
    LISTPROFILES) echo "profile_id profile type" ;;
  esac
}

# csv, json and --sort are handled by the lists themselves, all other formats by the wrapper below
ListFormat="table"
if [ "$OutputFormat" = "csv" ] || [ "$OutputFormat" = "json" ]; then
  ListFormat="$OutputFormat"
  OutputFormat=""
fi
if [ "$ListFormat" != "table" ] || [ -n "$SortBy" ]; then
  listColumnNames=$(listColumns "$1")
  if [ -z "$listColumnNames" ]; then
    echo "Error: --sort and the output formats csv and json are only supported for LISTDEVICES, DEVICEPROFILES and LISTPROFILES." >&2
    exit 1
  fi
  if [ -n "$SortBy" ] && [[ " $listColumnNames " != *" $SortBy "* ]]; then
    echo "Error: $1 can't be sorted by \"$SortBy\". Possible values: $listColumnNames" >&2
    exit 1
  fi
  if [ "$ListFormat" != "table" ] && [ -n "$OutputFilter" ]; then
    echo "Error: --outputfilter is not supported for the output formats csv and json." >&2
    exit 1
  fi
fi

# handle output format as wrapper to self
if [ -n "$OutputFormat" ]; then
  # call self again with arguments
  export BoxIP BoxUSER BoxPW RepeaterIP RepeaterUSER RepeaterPW
  output=$($0 $*)
  rc=$?

  if [ $rc -ne 0 ]; then
    echo "$(basename "$0"): error occured, output suppressed because option '-O|--outputformat ...' is provided" >&2
    exit $rc
  fi

  if [ -n "$OutputFilter" ]; then
    # apply output filter
    output=$(echo "$output" | egrep $OutputFilter)
  fi

  # quote non-numbered values (skip empty lines)
  output=$(echo "$output" | awk 'length($0) > 0 { if ($2 ~ "^[0-9]+$") print $1 " " $2; else print $1 " \"" $2 "\""; }')

  case $OutputFormat in
    influx)
      # convert to influx input data string with prefix 'fritz'
      echo "$output" | tr '\n' ',' | tr ' ' '=' | sed "s/,$//" | echo "fritz $(cat -)"
      exit $rc
      ;;
    graphite)
      # convert to . separated key=value (skip empty lines)
      echo "$output" | awk 'length($0) > 0 { print "fritz." $1 "=" $2 }'
      exit $rc
      ;;
    mrtg)
      # convert to 2-line separated bytes received/sent value
      echo "$output" | awk '$1 ~ /Bytes(Received|Sent)$/ { print $2 }'
      exit $rc
      ;;
    *)
      # unsupported OutputFormat
      echo "$(basename "$0"): error occured, '-O|--outputformat ...' active, but format not supported: $OutputFormat" >&2
      exit 1
      ;;
  esac
fi

# Storing shell parameters in variables
# Example:
# ./fritzBoxShell.sh WLAN_2G 1
# $1 = "WLAN_2G"
# $2 = "1"

option1="$1"
option2="$2"
option3="$3"
option4="$4"
### ----------------------------------------------------------------------------------------------------- ###
### --------- FUNCTION getSID is used to get a SID for all requests through AHA-HTTP-Interface----------- ###
### ------------------------------- SID is stored then in global variable ------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Global variable for SID
SID=""

getSID(){
  location="/upnp/control/deviceconfig"
  uri="urn:dslforum-org:service:DeviceConfig:1"
  action='X_AVM-DE_CreateUrlSID'

  SID=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep "NewX_AVM-DE_UrlSID" | awk -F">" '{print $2}' | awk -F"<" '{print $1}' | awk -F"=" '{print $2}')
  
  if [ -z "$SID" ]; then
    echo "No SID could be retrieved. Please check your username and password (save them with: ./fritzBoxShell.sh SETCREDENTIALS)."
  fi

}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------------- FUNCTION SetInternet FOR allowing / disallowing Internet --------------------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

SetInternet(){
        # Get the a valid SID
        getSID

        # param2 = profile
        # param3 = on/off

        wget -O /dev/null --post-data "sid=$SID&toBeBlocked=$option2&blocked=$option3&page=kidLis" "http://$BoxIP/data.lua" 2>/dev/null
        echo "Kindersicherung für $option2 steht auf $option3"
 
}

### ----------------------------------------------------------------------------------------------------- ###
### ----------- FUNCTION LEDswitch FOR SWITCHING ON OR OFF THE LEDS IN front of the Fritz!Box ----------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

LEDswitch(){
	# Get the a valid SID
	getSID

	# led_display=0 -> ON
	# led_display=1 -> DELAYED ON (20200106: not really slower that option 0 - NOT USED)
	# led_display=2 -> OFF
	if [ "$option2" = "0" ]; then LEDstate=2; fi # When
	if [ "$option2" = "1" ]; then LEDstate=0; fi

	# Check if device supports LED dimming
	json=$(wget -q -O - --post-data "xhr=1&sid=$SID&page=led" "http://$BoxIP/data.lua" | tr -d '"')
	if grep -q 'canDim:1' <<< "$json"
	then
		# Extract LED brightness
		dim=$(grep -o 'dimValue:[[:digit:]]*' <<< "$json" | cut -d : -f 2)
		[[ -z "$dim" || "$dim" -lt 1 || "$dim" -gt 3 ]] && dim=3

		wget -O /dev/null --post-data "sid=$SID&led_brightness=$dim&dimValue=$dim&led_display=$LEDstate&ledDisplay=$LEDstate&page=led&apply=" "http://$BoxIP/data.lua" 2>/dev/null

	else

		# For newer FritzOS (>5.5)
		if grep -q 'ledDisplay:' <<< "$json"
		then
			wget -O - --post-data "sid=$SID&apply=&page=led&ledDisplay=$LEDstate" "http://$BoxIP/data.lua" &>/dev/null
		else
			wget -O - --post-data "sid=$SID&led_display=$LEDstate&apply=" "http://$BoxIP/system/led_display.lua" &>/dev/null
		fi

	fi

	if [ "$option2" = "0" ]; then echo "LEDs switched OFF"; fi
	if [ "$option2" = "1" ]; then echo "LEDs switched ON"; fi

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}

### ----------------------------------------------------------------------------------------------------- ###
### ------ FUNCTION LEDbrightness FOR SETTING THE BRIGHTNESS OF THE LEDS IN front of the Fritz!Box ------ ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

LEDbrightness(){
	# Get the a valid SID
	getSID

	# led_display=0 -> ON
	# led_display=1 -> DELAYED ON (20200106: not really slower that option 0 - NOT USED)
	# led_display=2 -> OFF

	# Check if device supports LED dimming
	json=$(wget -q -O - --post-data "xhr=1&sid=$SID&page=led" "http://$BoxIP/data.lua" | tr -d '"')
	if grep -q 'canDim:1' <<< "$json"
	then
		# Extract LED state
		display=$(grep -o 'ledDisplay:[[:digit:]]*' <<< "$json" | cut -d : -f 2)
		[[ -z "$display" || "$display" -lt 0 || "$display" -gt 2 ]] && display=0

		# Extract LED brightness
		dim=$(grep -o 'dimValue:[[:digit:]]*' <<< "$json" | cut -d : -f 2)
		[[ -z "$dim" || "$dim" -lt 1 || "$dim" -gt 3 ]] && dim=3

		if [ "$option2" -eq 0 ]
		then
			display=2
		else
			display=0
			dim=$option2
		fi

		wget -O /dev/null --post-data "sid=$SID&led_brightness=$dim&dimValue=$dim&led_display=$display&ledDisplay=$display&page=led&apply=" "http://$BoxIP/data.lua" 2>/dev/null
		echo "Brightness set to $dim; LEDs switched $(if [ "$display" -eq 2 ]; then echo "OFF"; else echo "ON"; fi)"
	else
		echo "Brightness setting on this FritzBox not possible."
	fi

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}

### ----------------------------------------------------------------------------------------------------- ###
### --------- FUNCTION keyLockSwitch FOR ACTIVATING or DEACTIVATING the buttons on the Fritz!Box -------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

keyLockSwitch(){
	# Get the a valid SID
	getSID
	wget -O - --post-data "sid=$SID&keylock_enabled=$option2&apply=" "http://$BoxIP/system/keylocker.lua" 2>/dev/null
	if [ "$option2" = "0" ]; then echo "KeyLock NOT active"; fi
	if [ "$option2" = "1" ]; then echo "KeyLock active"; fi

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------- FUNCTION SIGNAL STRENGTH change ---------------------------------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

SignalStrengthChange(){
	# Get the a valid SID
	getSID

	# Check for possible values for signal strength
	# {"value":"1","text":"100 %"},{"value":"2","text":"50 %"},{"value":"3","text":"25 %"},{"value":"4","text":"12 %"},{"value":"5","text":"6 %"}

	if [ "$option2" = "100" ]; then SIGNALStrengthlevel=1;
		elif [ "$option2" = "50" ]; then SIGNALStrengthlevel=2;
		elif [ "$option2" = "25" ]; then SIGNALStrengthlevel=3;
		elif [ "$option2" = "12" ]; then SIGNALStrengthlevel=4;
		elif [ "$option2" = "6" ]; then SIGNALStrengthlevel=5;
		else DisplayArguments # No valid input given
	fi

	wget -O - --post-data "xhr=1&sid=$SID&page=chan&channelSelectMode=manual&autopowerlevel=$SIGNALStrengthlevel&apply=" "http://$BoxIP/data.lua" &>/dev/null

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------- FUNCTION WIREGUARD VPN connection change ------------------------------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

WireguardVPNstate(){
	# Get the a valid SID
	getSID

	connectionName="$option2"

	if [ "$option3" != "0" ] && [ "$option3" != "1" ]; then echo "Add 0 for switching OFF or 1 for switching ON."
	else
		connectionState=$option3
		if [ "$connectionState" = "1" ]; then connectionStateString="on";
		elif [ "$connectionState" = "0" ]; then connectionStateString="off";
		fi
		# Get the connection ID
		connectionID=$(wget -O - --post-data "xhr=1&sid=$SID&page=shareWireguard&xhrId=all" "http://$BoxIP/data.lua" 2>/dev/null | jq '.data.init.boxConnections | to_entries[] | select( .value.name == "'"$connectionName"'" ) | .key' | tr -d '"')
		
		# Switch on/off the connection if the connection was found
		if [ "$connectionID" != "" ]; then
			wget -O - --post-data "xhr=1&sid=$SID&page=shareWireguard&$connectionID=$connectionStateString&active_$connectionID=$connectionState&apply=" "http://$BoxIP/data.lua" &>/dev/null
			echo "$connectionName ($connectionID) successfully switched $connectionStateString."
		elif [ "$connectionID" == "" ]; then
			echo "$connectionName not found."
		fi

	fi

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION IPSEC VPN connection change --------------------------------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

IpSecVPNstate(){
	# Get the a valid SID
	getSID

	connectionName="$option2"

	if [ "$option3" != "0" ] && [ "$option3" != "1" ]; then echo "Add 0 for switching OFF or 1 for switching ON."
	else
		connectionState=$option3
		if [ "$connectionState" = "1" ]; then connectionStateString="on";
		elif [ "$connectionState" = "0" ]; then connectionStateString="off";
		fi
		# Get the connection ID
        connectionID=$(wget -O - "http://$BoxIP/api/v0/generic/vpn" --header="AUTHORIZATION: AVM-SID $SID" 2> /dev/null | jq '.connection[] | select(.name == "'"$connectionName"'").UID // empty' --raw-output)
		
		# Switch on/off the connection if the connection was found
		if [ "$connectionID" != "" ]; then
            curl "http://$BoxIP/api/v0/generic/vpn/connection/$connectionID"  \
             -X PUT \
             -H "AUTHORIZATION: AVM-SID $SID" \
             -H 'Content-Type: application/json' \
             --data-raw '{"activated":"'"$connectionState"'"}' &> /dev/null \
             && echo "$connectionName ($connectionID) successfully switched $connectionStateString."
		elif [ "$connectionID" == "" ]; then
			echo "$connectionName not found."
		fi

	fi

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------- FUNCTION get_filtered_clients - TR-064 Protocol --------------------------- ###
### -------------- Function to get total number of 2.4 Ghz, 5 Ghz, ethernet or all clients -------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Function for SOAP requests
soap_request() {
    local location=$1
    local service=$2
    local action=$3
    local body=$4
    local FRITZBOX_URL="http://$BoxIP:49000"
    local USERNAME=$BoxUSER
    local PASSWORD=$BoxPW

    curl -m 25 --anyauth -s -u "$USERNAME:$PASSWORD" \
        -H 'Content-Type: text/xml; charset="utf-8"' \
        -H "SOAPAction: \"$service#$action\"" \
        -d "$body" \
        "$FRITZBOX_URL$location"
}

get_ip_from_mac() {
    local mac=$1
    local show_ip=$2  # Parameter that indicates whether the IP address should be retrieved

    # If the -withIP parameter is set, retrieve the IP address
    if [ "$show_ip" == "-withIP" ]; then
        local SOAP_BODY='<?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" 
                    s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
            <s:Body>
                <u:GetSpecificHostEntry xmlns:u="urn:dslforum-org:service:Hosts:1">
                    <NewMACAddress>'$mac'</NewMACAddress>
                </u:GetSpecificHostEntry>
            </s:Body>
        </s:Envelope>'

        # Use curl to send the SOAP request (replace this with your actual method)
        local response=$(soap_request "/upnp/control/hosts" "urn:dslforum-org:service:Hosts:1" "GetSpecificHostEntry" "$SOAP_BODY")
        local ip=$(echo "$response" | xmlstarlet sel -t -v "//NewIPAddress" 2>/dev/null)

        echo "$ip"
    else
        echo ""  # If -withIP is not set, leave the IP empty
    fi
}

get_filtered_clients() {
    local filter=$1
    local show_ip=$2  # Parameter that indicates whether the IP address should be retrieved

    # Retrieve the host list
    local SOAP_BODY='<?xml version="1.0" encoding="utf-8"?>
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" 
                s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
        <s:Body>
            <u:GetMeshListPath xmlns:u="urn:dslforum-org:service:Hosts:1" />
        </s:Body>
    </s:Envelope>'

    local mesh_list_xml=$(soap_request "/upnp/control/hosts" "urn:dslforum-org:service:Hosts:1" "X_AVM-DE_GetMeshListPath" "$SOAP_BODY")
    local mesh_list_path=$(echo "$mesh_list_xml" | xmlstarlet sel -t -v "//NewX_AVM-DE_MeshListPath")

    if [[ -z "$mesh_list_path" ]]; then
        echo "Error: Could not retrieve mesh list."
        return 1
    fi

    # Retrieve the Security Port
    location="/upnp/control/deviceinfo"
    uri="urn:dslforum-org:service:DeviceInfo:1"
    action="GetSecurityPort"
    securityPort=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSecurityPort | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
    
    # Retrieve the mesh list
    local sid=$(echo "$mesh_list_path" | grep -o 'sid=[^&]*' | cut -d'=' -f2)

    local mesh_url="https://$BoxIP:$securityPort/meshlist.lua?sid=$sid"

    # echo "DEBUG: Retrieving the mesh list from: $mesh_url"

    # Retrieve the mesh list
    local mesh_list_json=$(curl -s -k -m 30 --anyauth -u "$BoxUSER:$BoxPW" "$mesh_url")

    # Check if the response is HTML (e.g., an error page)
    if echo "$mesh_list_json" | grep -iq "<html>"; then
        echo "Error: Received HTML response (likely an authentication problem)."
        return 1
    fi

    # Check if the response is valid JSON
    if ! echo "$mesh_list_json" | jq empty 2>/dev/null; then
        echo "Error: Retrieved JSON data is invalid."
        echo "DEBUG: Raw data:"
        echo "$mesh_list_json"
        return 1
    fi

    # Clean the JSON data and fix common Fritz!Box JSON issues
    mesh_list_json=$(echo "$mesh_list_json" | tr -d '\r' | sed 's/\\//g')

    if [ -z "$mesh_list_json" ]; then
        echo "Error: mesh_list_json is empty!"
        return 1
    fi

    # Additional JSON cleaning for Fritz!Box specific issues
    # Remove trailing commas and fix common JSON syntax issues
    mesh_list_json=$(echo "$mesh_list_json" | sed 's/,\s*}/}/g' | sed 's/,\s*]/]/g')
    
    # Fix specific Fritz!Box JSON issues
    # Fix malformed quoted strings like: "field": " """, -> "field": "",
    mesh_list_json=$(echo "$mesh_list_json" | sed 's/: " """,/: "",/g')
    # Fix other quote issues: "field": """, -> "field": "",
    mesh_list_json=$(echo "$mesh_list_json" | sed 's/: """,/: "",/g')

    # Validate JSON before processing
    if ! echo "$mesh_list_json" | jq empty 2>/dev/null; then
        echo "Error: JSON data from Fritz!Box is malformed."
        echo "Attempting to save raw data for debugging..."
        
        # Save raw data to a debug file
        debug_file="tmp_rovodev_mesh_debug_$(date +%s).json"
        echo "$mesh_list_json" > "$debug_file"
        echo "Raw mesh data saved to: $debug_file"
        echo "Please check this file for JSON syntax errors."
        
        # Try to identify the specific error location
        error_info=$(echo "$mesh_list_json" | jq empty 2>&1 | head -1)
        echo "JSON Error: $error_info"
        
        # Try to extract line 4389 if it exists
        if echo "$error_info" | grep -q "line 4389"; then
            echo "Problematic line 4389:"
            sed -n '4389p' "$debug_file" 2>/dev/null || echo "Could not extract line 4389"
        fi
        
        return 1
    fi

    # Filtering the devices based on the specified filter
    local clients=""
    echo "DEBUG: Applying filter '$filter' to the mesh list..."

	case "$filter" in
		"2.4")
			# Filter for 2.4 GHz (only WLAN devices)
			clients=$(echo "$mesh_list_json" | jq -r '.nodes[] | select(.device_name != "fritz.repeater" and .device_name != "fritz.box") | select(.node_interfaces[] | .type == "WLAN" and .current_channel_info?.primary_freq < 3000000) | {mac: .node_interfaces[].mac_address, name: .device_name, type: "WLAN_2G", ip: .node_interfaces[].ip_address, status: (if (.node_interfaces[].node_links | length) > 0 then "ONLINE" else "OFFLINE" end)}')
			;;
		"5")
			# Filter for 5 GHz (only WLAN devices)
			clients=$(echo "$mesh_list_json" | jq -r '.nodes[] | select(.device_name != "fritz.repeater" and .device_name != "fritz.box") | select(.node_interfaces[] | .type == "WLAN" and .current_channel_info?.primary_freq >= 5000000) | {mac: .node_interfaces[].mac_address, name: .device_name, type: "WLAN_5G", ip: .node_interfaces[].ip_address, status: (if (.node_interfaces[].node_links | length) > 0 then "ONLINE" else "OFFLINE" end)}')
			;;
		"ETH")
			# Filter for Ethernet (only LAN devices)
			clients=$(echo "$mesh_list_json" | jq -r '.nodes[] | select(.device_name != "fritz.repeater" and .device_name != "fritz.box") | select(.node_interfaces[] | .type == "LAN") | {mac: .node_interfaces[].mac_address, name: .device_name, type: "ETH", ip: .node_interfaces[].ip_address, status: (if (.node_interfaces[].node_links | length) > 0 then "ONLINE" else "OFFLINE" end)}')
			;;
		"all")
			# Clear clients variable
			clients=""

			# Filter for 2.4 GHz WLAN
			clients+=$(echo "$mesh_list_json" | jq -r '.nodes[] | select(.device_name != "fritz.repeater" and .device_name != "fritz.box") | select(.node_interfaces[] | .type == "WLAN" and .current_channel_info?.primary_freq < 3000000) | {mac: .node_interfaces[].mac_address, name: .device_name, type: "WLAN_2G", ip: .node_interfaces[].ip_address, status: (if (.node_interfaces[].node_links | length) > 0 then "ONLINE" else "OFFLINE" end)}')
			

			# Filter for 5 GHz WLAN
			clients+=$(echo "$mesh_list_json" | jq -r '.nodes[] | select(.device_name != "fritz.repeater" and .device_name != "fritz.box") | select(.node_interfaces[] | .type == "WLAN" and .current_channel_info?.primary_freq >= 5000000) | {mac: .node_interfaces[].mac_address, name: .device_name, type: "WLAN_5G", ip: .node_interfaces[].ip_address, status: (if (.node_interfaces[].node_links | length) > 0 then "ONLINE" else "OFFLINE" end)}')
			

			# Filter for Ethernet (LAN)
			clients+=$(echo "$mesh_list_json" | jq -r '.nodes[] | select(.device_name != "fritz.repeater" and .device_name != "fritz.box") | select(.node_interfaces[] | .type == "LAN") | {mac: .node_interfaces[].mac_address, name: .device_name, type: "ETH", ip: .node_interfaces[].ip_address, status: (if (.node_interfaces[].node_links | length) > 0 then "ONLINE" else "OFFLINE" end)}')

			;;
		*)
			echo "Invalid filter. Available options: 2.4, 5, ETH, all"
			return 1
			;;
	esac

    # Remove duplicate devices based on MAC address but display device names
    unique_clients=$(echo "$clients" | jq -s 'map({mac, name, type, ip, status}) | unique_by(.mac)')

    # echo "$unique_clients" > unique_clients_debug.json

    # Only fetch IP addresses if -withIP parameter is specified (efficiency improvement)
    if [ "$show_ip" == "-withIP" ]; then
        echo "Fetching IP addresses for devices (this may take a moment)..."
        
        # Create a temporary file to avoid Windows/Cygwin jq variable issues
        temp_clients_file=$(mktemp)
        echo "$unique_clients" > "$temp_clients_file"
        
        # Get the total number of clients for progress indication
        total_clients=$(jq 'length' "$temp_clients_file")
        current=0
        
        # Process each client individually to avoid shell variable issues
        while IFS= read -r client_json; do
            current=$((current + 1))
            echo "Processing device $current/$total_clients..."
            
            # Extract MAC address safely without shell variables in jq
            mac=$(echo "$client_json" | jq -r '.mac')
            
            # Get IP address for this MAC
            ip=$(get_ip_from_mac "$mac" "$show_ip")
            
            # Update the client entry with IP if found
            if [ -n "$ip" ] && [ "$ip" != "" ]; then
                # Update the specific client in the temp file
                jq --arg mac "$mac" --arg ip "$ip" 'map(if .mac == $mac then .ip = $ip else . end)' "$temp_clients_file" > "${temp_clients_file}.tmp"
                mv "${temp_clients_file}.tmp" "$temp_clients_file"
            fi
        done < <(jq -c '.[]' "$temp_clients_file")
        
        # Read the updated clients back
        unique_clients=$(cat "$temp_clients_file")
        rm -f "$temp_clients_file" "${temp_clients_file}.tmp"
        
        echo "IP address lookup completed."
    else
        echo "Skipping IP address lookup (use -withIP to include IP addresses)"
    fi

	unique_clients=$(echo "$unique_clients" | jq 'sort_by(.type)')

    # Count the filtered devices (only unique)
    local num_clients=$(echo "$unique_clients" | jq length)

    # Count the ONLINE and OFFLINE devices
    local online_count=$(echo "$unique_clients" | jq '[.[] | select(.status == "ONLINE")] | length')
    local offline_count=$(echo "$unique_clients" | jq '[.[] | select(.status == "OFFLINE")] | length')

    # Output the total number and the online/offline count
    echo 
	echo "Found devices: $num_clients"
    echo "ONLINE: $online_count | OFFLINE: $offline_count"
    echo 

    # Create the header line, matching the data
    header="Type\tClient Name\tIP Address\tMAC Address\tStatus"

    # Output the devices in a format suitable for `column` (with header)
    (
        echo -e "$header"
        echo "$unique_clients" | jq -r '.[] | "\(.type)\t\(.name)\t\(.ip // "No IP")\t\(.mac)\t\(.status)"'
    ) | column -t -s $'\t'
}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------- FUNCTIONS for devices and filter profiles - TR-064 Protocol -------------------- ###
### ------- Everything is read with a few requests, independent of the number of devices (Issue #55) ---- ###
### ----------------------------------------------------------------------------------------------------- ###

# Separates the fields in DEVICES and PROFILES. It can't be part of a device or profile name.
FS_CHAR=$'\037'

# One line per device:  index, name, MAC, IP, interface, active (0/1), landevice ID, filter profile ID
DEVICES=""
# One line per profile: filter profile ID, name, type
PROFILES=""

HOSTS_LOCATION="/upnp/control/hosts"
HOSTS_SERVICE="urn:dslforum-org:service:Hosts:1"
HOSTFILTER_LOCATION="/upnp/control/x_hostfilter"
HOSTFILTER_SERVICE="urn:dslforum-org:service:X_AVM-DE_HostFilter:1"

# Parameters: location, service, action and optional the XML of the action arguments
tr064Request() {
	soap_request "$1" "$2" "$3" "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$3 xmlns:u='$2'>$4</u:$3></s:Body></s:Envelope>"
}

# Sends a request to data.lua. Parameters: page and optional further key=value pairs
dataLuaRequest() {
	local page="$1" pair
	local args=()
	shift
	for pair in "$@"; do args+=(--data-urlencode "$pair"); done
	curl -s -m 60 "http://$BoxIP/data.lua" -d "xhr=1" -d "sid=$SID" -d "page=$page" ${args[@]+"${args[@]}"}
}

logoutSID() {
	[ -n "$SID" ] && curl -s -m 5 -o /dev/null "http://$BoxIP/home/home.lua?sid=$SID&logout=1"
	SID=""
}

requireProfileTools() {
	local tool
	for tool in jq xmlstarlet; do
		if ! command -v "$tool" &> /dev/null; then
			echo "Error: $tool is required for this action, but it is not installed on this machine." >&2
			return 1
		fi
	done
}

# Converts tab separated lines to the internal format. Names are chosen by devices in the network,
# so control characters are removed. Otherwise they could send escape sequences to the terminal.
toFields() {
	LC_ALL=C tr -d '\000-\010\013-\037\177' | LC_ALL=C sed $'s/\xc2[\x80-\x9f]/?/g' | tr '\t' '\037'
}

# Fills PROFILES
loadProfiles() {
	local xml html

	xml=$(tr064Request "$HOSTFILTER_LOCATION" "$HOSTFILTER_SERVICE" "GetFilterProfiles" | xmlstarlet sel -T -t -v "//NewFilterProfileList" 2>/dev/null)
	if [ -n "$xml" ]; then
		# The names of the default profiles are empty, their type is used instead
		PROFILES=$(xmlstarlet sel -T -t -m "//FilterProfile" \
			-v "normalize-space(FilterProfileID)" -o $'\t' \
			-v "normalize-space(Name)" -o $'\t' \
			-v "normalize-space(FilterProfileType)" -n <<< "$xml" 2>/dev/null | \
			toFields | awk -F "$FS_CHAR" -v OFS="$FS_CHAR" '$1 != "" { if ($2 == "") $2 = $3; print $1, $2, $3 }')
	else
		# Older FRITZ!OS versions: read the table of the web interface
		[ -z "$SID" ] && getSID >&2
		[ -z "$SID" ] && return 1
		html=$(dataLuaRequest "kidPro")
		PROFILES=$(tr '\t\r\n' '   ' <<< "$html" | awk '{ gsub(/<tr/, "\n<tr"); print }' | awk '
			match($0, /filtprof[0-9]+/) {
				id = substr($0, RSTART, RLENGTH); name = ""
				if (match($0, /data-name="[^"]+"/)) name = substr($0, RSTART + 11, RLENGTH - 12)
				else if (match($0, /<span[^>]*>[^<]+</)) { name = substr($0, RSTART, RLENGTH - 1); sub(/^[^>]*>/, "", name) }
				else if (match($0, /title="[^"]+"/)) name = substr($0, RSTART + 7, RLENGTH - 8)
				gsub(/&lt;/, "<", name); gsub(/&gt;/, ">", name); gsub(/&quot;|&#34;/, "\"", name)
				gsub(/&apos;|&#39;/, "\047", name); gsub(/&amp;/, "\\&", name) # Has to be the last one
				if (!seen[id]++) print id "\t" (name == "" ? id : name) "\t"
			}' | toFields)
	fi

	[ -n "$PROFILES" ]
}

# Fills DEVICES
loadDevices() {
	local path hosts ids

	path=$(tr064Request "$HOSTS_LOCATION" "$HOSTS_SERVICE" "X_AVM-DE_GetHostListPath" | xmlstarlet sel -T -t -v "//NewX_AVM-DE_HostListPath" 2>/dev/null)
	[ -z "$path" ] && return 1

	hosts=$(curl -s -m 60 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$path" | xmlstarlet sel -T -t -m "//Item" \
		-v "normalize-space(Index)" -o $'\t' \
		-v "normalize-space(HostName)" -o $'\t' \
		-v "normalize-space(MACAddress)" -o $'\t' \
		-v "normalize-space(IPAddress)" -o $'\t' \
		-v "normalize-space(InterfaceType)" -o $'\t' \
		-v "normalize-space(Active)" -o $'\t' \
		-v "normalize-space(X_AVM-DE_FilterProfileID)" -n 2>/dev/null | toFields)
	[ -z "$hosts" ] && return 1

	# The landevice IDs are only available in the web interface. Offline devices are in "passive".
	[ -z "$SID" ] && getSID >&2
	if [ -n "$SID" ]; then
		ids=$(dataLuaRequest "netDev" "xhrId=all" | jq -r '(.data.active[]?, .data.passive[]?) | [(.mac // ""), (.ipv4.ip? // ""), (.UID // "")] | @tsv' 2>/dev/null | toFields)
	fi

	DEVICES=$( { echo "$ids"; echo "--"; echo "$hosts"; } | awk -F "$FS_CHAR" -v OFS="$FS_CHAR" '
		!hosts && $0 == "--" { hosts = 1; next }
		!hosts { if ($1 != "") uid["mac" toupper($1)] = $3; else if ($2 != "") uid["ip" $2] = $3; next }
		$1 != "" { print $1, $2, $3, $4, $5, $6, ($3 != "" ? uid["mac" toupper($3)] : uid["ip" $4]), $7 }')
}

# Returns the filter profile ID of a device (parameter: landevice ID) from the web interface
readProfileFromWeb() {
	dataLuaRequest "edit_device" "dev=$1" | jq -r '.data.vars.dev.netAccess.kisi.profiles.selected // empty' 2>/dev/null
}

# Older FRITZ!OS versions don't return the profiles in the device list, so every device has to be requested.
loadMissingProfiles() {
	local index name mac ip interface active uid profile result=""

	awk -F "$FS_CHAR" '$8 != "" { found = 1 } END { exit !found }' <<< "$DEVICES" && return
	[ -z "$SID" ] && return

	echo "This FRITZ!OS version requires one request per device, this can take some minutes..." >&2
	while IFS="$FS_CHAR" read -r index name mac ip interface active uid profile; do
		[ -n "$uid" ] && profile=$(readProfileFromWeb "$uid" < /dev/null)
		result+="$index$FS_CHAR$name$FS_CHAR$mac$FS_CHAR$ip$FS_CHAR$interface$FS_CHAR$active$FS_CHAR$uid$FS_CHAR$profile"$'\n'
	done <<< "$DEVICES"
	DEVICES="${result%$'\n'}"
}

# Prints lines from stdin as table, first line is the header. The columns are as wide as their longest value.
# Not done with printf or awk, because some versions count bytes and misalign names with umlauts.
printTable() {
	local line i row total=0
	local lines=() fields=() widths=()

	while IFS= read -r line; do
		lines+=("$line")
		IFS="$FS_CHAR" read -r -a fields <<< "$line"
		for i in "${!fields[@]}"; do
			[ "${#fields[i]}" -gt "${widths[i]:-0}" ] && widths[i]=${#fields[i]}
		done
	done
	for i in "${widths[@]}"; do total=$((total + i + 2)); done

	for line in "${lines[@]}"; do
		IFS="$FS_CHAR" read -r -a fields <<< "$line"
		row=""
		for i in "${!fields[@]}"; do
			row+="${fields[i]}$(printf '%*s' "$((widths[i] - ${#fields[i]} + 2))" "")"
		done
		echo "${row%"${row##*[! ]}"}"
		if [ "$total" -gt 0 ]; then # Line below the header
			printf '%*s\n' "$((total - 2))" "" | tr ' ' '-'
			total=0
		fi
	done
}

# Sorts lines from stdin by the column --sort, devices with the same value by name. Empty values are last.
# Parameter: action
sortList() {
	if [ -z "$SortBy" ]; then
		cat
		return
	fi
	awk -F "$FS_CHAR" -v OFS="$FS_CHAR" -v columns="$(listColumns "$1")" -v by="$SortBy" '
		BEGIN { n = split(columns, c, " "); for (i = 1; i <= n; i++) col[c[i]] = i }
		{
			key = $(col[by])
			empty = (key == "") ? 1 : 0
			if (by == "ip" && split(key, p, ".") == 4) key = sprintf("%03d%03d%03d%03d", p[1], p[2], p[3], p[4])
			else if (by == "index" || by ~ /_id$/) { gsub(/[^0-9]/, "", key); key = sprintf("%015.0f", key) }
			else if (by == "active") key = (key == "Yes") ? 0 : 1
			print empty, key, (("name" in col) ? $(col["name"]) : ""), $0
		}' | sort -s -f -t "$FS_CHAR" -k1,1 -k2,2 -k3,3 | cut -d "$FS_CHAR" -f 4-
}

# Prints lines from stdin as table, CSV or JSON. Parameters: action and header of the table
printList() {
	if [ "$ListFormat" = "table" ]; then
		{
			tr '|' '\037' <<< "$2"
			sortList "$1" | awk -F "$FS_CHAR" -v OFS="$FS_CHAR" '{ for (i = 1; i <= NF; i++) if ($i == "") $i = "N/A"; print }'
		} | printTable
		return
	fi

	sortList "$1" | jq -R -s -r --arg columns "$(listColumns "$1")" --arg format "$ListFormat" '
		($columns | split(" ")) as $keys
		| split("\n") | map(select(length > 0) | split("\u001f"))
		| if $format == "csv" then
			($keys | join(",")), (.[] | @csv)
		else
			map(. as $row | reduce range($keys | length) as $i ({}; .[$keys[$i]] = (
				$row[$i] | if . == "" then null
				elif $keys[$i] == "index" then tonumber
				elif $keys[$i] == "active" then . == "Yes"
				else . end)))
		end'
}

# Prints DEVICES for the output: with the profile name as additional field
readableDevices() {
	{ echo "$PROFILES"; echo "--"; echo "$DEVICES"; } | awk -F "$FS_CHAR" -v OFS="$FS_CHAR" '
		!devices && $0 == "--" { devices = 1; next }
		!devices { names[$1] = $2; next }
		{
			# VPN connections have no MAC address. The box reports the default profile for them, but does not apply it.
			if ($3 == "") $8 = ""
			$9 = ($8 in names) ? names[$8] : $8
			$6 = ($6 == "1") ? "Yes" : "No"
			print
		}'
}

loadDevicesAndProfiles() {
	requireProfileTools || return 1
	if ! loadDevices; then
		echo "Error: The device list could not be read. Please check the IP address, username and password." >&2
		logoutSID
		return 1
	fi
	loadProfiles || echo "Warning: The names of the filter profiles could not be read." >&2
}

ListAllDevices() {
	loadDevicesAndProfiles || return 1
	loadMissingProfiles
	logoutSID

	readableDevices | awk -F "$FS_CHAR" -v OFS="$FS_CHAR" '{ print $1, $2, $3, $4, $5, $6, $7, $9 }' | \
		printList LISTDEVICES "No|Device Name|MAC Address|IP Address|Interface|Active|LAN-Dev-ID|Profile"
	[ "$ListFormat" = "table" ] || return 0
	echo ""
	echo "Total devices: $(grep -c . <<< "$DEVICES")"
}

ListDevicesWithProfiles() {
	loadDevicesAndProfiles || return 1
	DEVICES=$(awk -F "$FS_CHAR" '$6 == "1"' <<< "$DEVICES")
	if [ -z "$DEVICES" ]; then
		logoutSID
		if [ "$ListFormat" = "table" ]; then
			echo "No active devices found."
		else
			printList DEVICEPROFILES < /dev/null
		fi
		return 0
	fi
	loadMissingProfiles
	logoutSID

	readableDevices | awk -F "$FS_CHAR" -v OFS="$FS_CHAR" '{ print $2, $3, $4, $7, $8, $9 }' | \
		printList DEVICEPROFILES "Device Name|MAC Address|IP Address|LAN-Dev-ID|Profile ID|Profile"
	[ "$ListFormat" = "table" ] || return 0
	echo ""
	echo "Active devices: $(grep -c . <<< "$DEVICES") (use LISTDEVICES to include offline devices)"
}

ListProfiles() {
	requireProfileTools || return 1
	if ! loadProfiles; then
		echo "Error: The filter profiles could not be read. Please check the IP address, username and password." >&2
		logoutSID
		return 1
	fi
	logoutSID

	sort -t "$FS_CHAR" -k1.9n <<< "$PROFILES" | printList LISTPROFILES "Profile ID|Profile Name|Type"
	[ "$ListFormat" = "table" ] || return 0
	echo ""
	echo "Usage: ./fritzBoxShell.sh SETPROFILE <device> <profile>"
	echo "  <device>:  name, MAC address, IP address or LAN-Dev-ID (see LISTDEVICES)"
	echo "  <profile>: name or ID"
}

# Prints all devices matching the LAN-Dev-ID (with or without "landevice"), MAC, IP or name
findDevice() {
	QUERY="$1" awk -F "$FS_CHAR" '
		BEGIN { q = ENVIRON["QUERY"]; id = (q ~ /^[0-9]+$/) ? "landevice" q : q }
		$7 != "" && $7 == id { byId = byId $0 "\n" }
		toupper($3) == toupper(q) || $4 == q { byAddress = byAddress $0 "\n" }
		$2 == q { byName = byName $0 "\n" }
		END { printf "%s", (byId != "" ? byId : (byAddress != "" ? byAddress : byName)) }' <<< "$DEVICES"
}

# Prints all profiles matching the ID (with or without "filtprof") or name
findProfile() {
	QUERY="$1" awk -F "$FS_CHAR" '
		BEGIN { q = ENVIRON["QUERY"]; id = (q ~ /^[0-9]+$/) ? "filtprof" q : q }
		$1 == id { byId = byId $0 "\n" }
		$2 == q { byName = byName $0 "\n" }
		END { printf "%s", (byId != "" ? byId : byName) }' <<< "$PROFILES"
}

# Returns the current profile ID. Parameters: MAC, IP and landevice ID of the device
readCurrentProfile() {
	local profile=""
	if loadDevices; then
		profile=$(MAC="$1" IP="$2" awk -F "$FS_CHAR" '(ENVIRON["MAC"] != "") ? $3 == ENVIRON["MAC"] : $4 == ENVIRON["IP"] { print $8; exit }' <<< "$DEVICES")
	fi
	[ -z "$profile" ] && [ -n "$3" ] && [ -n "$SID" ] && profile=$(readProfileFromWeb "$3")
	echo "$profile"
}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------------- FUNCTION SetProfile FOR putting a device into a profiles list ---------------- ###
### --------- Uses TR-064, for older FRITZ!OS versions and devices without IP the web interface --------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Parameters: <device> <profile> or <device name> <device ID> <profile>
SetProfile() {
	if [ -z "$1" ] || [ -z "$2" ]; then
		echo "Usage: ./fritzBoxShell.sh SETPROFILE <device> <profile>" >&2
		return 1
	fi
	loadDevicesAndProfiles || return 1
	setProfileOfDevice "$@"
	local rc=$?
	logoutSID
	return $rc
}

setProfileOfDevice() {
	local device="$1" expectedName="" profile="$2"
	local matches name mac ip uid current profileId profileName response error try

	if [ -n "$3" ]; then
		expectedName="$1"; device="$2"; profile="$3"
		# Also accept <device ID> <device name> <profile>
		if [[ "$1" =~ ^(landevice)?[0-9]+$ ]] && [[ ! "$2" =~ ^(landevice)?[0-9]+$ ]]; then
			expectedName="$2"; device="$1"
		fi
	fi

	matches=$(findDevice "$device")
	if [ -z "$matches" ]; then
		echo "Error: Device \"$device\" not found. All devices are listed with: ./fritzBoxShell.sh LISTDEVICES" >&2
		return 1
	elif [ "$(grep -c . <<< "$matches")" -gt 1 ]; then
		echo "Error: There are several devices \"$device\". Please use the LAN-Dev-ID or MAC address:" >&2
		awk -F "$FS_CHAR" '{ print "  " $7 " " $3 " " $4 " " $2 }' <<< "$matches" >&2
		return 1
	fi
	IFS="$FS_CHAR" read -r _ name mac ip _ _ uid current <<< "$matches"
	if [ -n "$expectedName" ] && [ "$expectedName" != "$name" ]; then
		echo "Error: The device with the ID \"$device\" is \"$name\" and not \"$expectedName\". Nothing was changed." >&2
		return 1
	fi

	matches=$(findProfile "$profile")
	if [ -z "$matches" ]; then
		echo "Error: Profile \"$profile\" not found. All profiles are listed with: ./fritzBoxShell.sh LISTPROFILES" >&2
		return 1
	elif [ "$(grep -c . <<< "$matches")" -gt 1 ]; then
		echo "Error: There are several profiles \"$profile\". Please use the profile ID." >&2
		return 1
	fi
	IFS="$FS_CHAR" read -r profileId profileName _ <<< "$matches"

	if [ "$current" = "$profileId" ]; then
		echo "Device $name (${uid:-$mac}) is already in profile $profileName ($profileId)"
		return 0
	fi

	error="401"
	if [ -n "$ip" ]; then
		response=$(tr064Request "$HOSTFILTER_LOCATION" "$HOSTFILTER_SERVICE" "AddHostEntryToFilterProfile" \
			"<NewIPv4Address>$ip</NewIPv4Address><NewFilterProfileID>$profileId</NewFilterProfileID>")
		if [[ "$response" == *"AddHostEntryToFilterProfileResponse"* ]]; then
			error=""
		elif [[ "$response" == *"<errorCode>"* ]]; then
			error=$(sed -n 's/.*<errorCode>\([0-9]*\)<.*/\1/p' <<< "$response")
		fi
	fi

	# 401: unknown action (older FRITZ!OS version), 714: unknown IP address
	if [ "$error" = "401" ] || [ "$error" = "714" ]; then
		if [ -z "$uid" ] || [ -z "$name" ] || [ -z "$SID" ]; then
			echo "Error: The profile of this device can't be changed, because its name, IP address or LAN-Dev-ID is unknown." >&2
			return 1
		fi
		# The name is part of the form and has to be the current one, otherwise the device is renamed
		dataLuaRequest "edit_device" "dev_name=$name" "dev=$uid" "kisi_profile=$profileId" "apply=true" > /dev/null
	elif [ -n "$error" ]; then
		echo "Error: The Fritz!Box refused the change (error $error: $(sed -n 's/.*<errorDescription>\([^<]*\)<.*/\1/p' <<< "$response"))" >&2
		return 1
	fi

	# The web interface doesn't report failures, so check the result
	for try in 1 2 3; do
		if [ "$(readCurrentProfile "$mac" "$ip" "$uid")" = "$profileId" ]; then
			echo "Device $name (${uid:-$mac}) moved to profile $profileName ($profileId)"
			return 0
		fi
		[ "$try" -lt 3 ] && sleep 1
	done
	echo "Error: Device $name (${uid:-$mac}) could not be moved to profile $profileName ($profileId)." >&2
	return 1
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------ FUNCTION DeviceBlock - Block internet access for a device ------------------ ###
### ----------------------- Uses TR-064 X_AVM-DE_HostFilter service for device blocking ----------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Get device IP address by looking up device name in Fritz!Box
getDeviceIP() {
    local device_name="$1"
    
    # Check if device_name is already an IP address
    if [[ "$device_name" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        echo "$device_name"
        return 0
    fi
    
    # Known devices (for quick lookup)
    case "$device_name" in
        "AlexaBad")
            echo "192.168.178.125"
            return 0
            ;;
    esac
    
    # Dynamic lookup using Fritz!Box device list
    # Get SID for device lookup
    if ! getSID; then
        return 1
    fi
    
    # Get network device data
    netdev_response=$(wget -q -O - --post-data "xhr=1&sid=$SID&page=netDev&xhrId=all" "http://$BoxIP/data.lua" 2>/dev/null)
    
    if [ -z "$netdev_response" ]; then
        return 1
    fi
    
    # Look for device by name in active devices
    if command -v jq &> /dev/null; then
        # Use jq for precise JSON parsing
        device_ip=$(echo "$netdev_response" | jq -r --arg name "$device_name" '.data.active[]? | select(.name == $name) | .ip // empty' 2>/dev/null)
        
        if [ -n "$device_ip" ] && [ "$device_ip" != "null" ]; then
            echo "$device_ip"
            # Logout SID
            wget -O /dev/null "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null 2>&1
            return 0
        fi
    fi
    
    # Fallback: grep-based search (less precise but works without jq)
    if echo "$netdev_response" | grep -q "\"name\":\"$device_name\""; then
        # Try to extract IP address from the JSON around the device name
        device_line=$(echo "$netdev_response" | grep -A10 -B10 "\"name\":\"$device_name\"" | grep -o '"ip":"[^"]*"' | head -1 | cut -d'"' -f4)
        
        if [ -n "$device_line" ] && [[ "$device_line" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            echo "$device_line"
            # Logout SID  
            wget -O /dev/null "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null 2>&1
            return 0
        fi
    fi
    
    # Cleanup and return failure
    wget -O /dev/null "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null 2>&1
    return 1
}

# Block/unblock device using TR-064 HostFilter service
setDeviceWANAccess() {
    local device_name="$1"
    local ip_address="$2"
    local disallow="$3"  # 1 = block, 0 = allow
    local action_desc="$4"
    
    # TR-064 service details
    local location="/upnp/control/x_hostfilter"
    local uri="urn:dslforum-org:service:X_AVM-DE_HostFilter:1"
    local action="DisallowWANAccessByIP"
    local soap_action="$uri#$action"
    
    # Create SOAP envelope (exact format from working forum solution)
    local soap_envelope="<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'><NewIPv4Address>$ip_address</NewIPv4Address><NewDisallow>$disallow</NewDisallow></u:$action></s:Body></s:Envelope>"
    
    # Send TR-064 request (using HTTPS and port 49443 as per forum solution)
    response=$(curl -k -m 10 --anyauth -u "$BoxUSER:$BoxPW" \
        "https://$BoxIP:49443$location" \
        -H 'Content-Type: text/xml; charset="utf-8"' \
        -H "SoapAction:$soap_action" \
        -d "$soap_envelope" \
        -s 2>/dev/null)
    
    # Check response
    if [ $? -eq 0 ]; then
        if [ -n "$response" ]; then
            # Check for errors in response
            if echo "$response" | grep -q "soap:Fault\|errorCode\|UPnPError"; then
                echo "ERROR: TR-064 request failed"
                echo "$response" | grep -A5 -B5 "errorCode\|faultstring\|UPnPError" 2>/dev/null || echo "$response"
                return 1
            else
                echo "$action_desc successful for $device_name ($ip_address)"
                return 0
            fi
        else
            echo "$action_desc successful for $device_name ($ip_address)"
            return 0
        fi
    else
        echo "ERROR: TR-064 request failed (curl error)"
        return 1
    fi
}

# Control device internet access
controlDeviceInternet() {
    local device_name="$1"
    local block_action="$2"  # "BLOCK" or "UNBLOCK"
    
    # Get device IP address
    device_ip=$(getDeviceIP "$device_name")
    if [ -z "$device_ip" ]; then
        echo "ERROR: Could not determine IP address for device: $device_name"
        echo "Available options:"
        echo "  1. Check device name spelling (case-sensitive)"
        echo "  2. Use IP address directly: ./fritzBoxShell.sh DEVICE$block_action \"192.168.178.XXX\""
        echo "  3. Check Fritz!Box web interface for correct device name"
        return 1
    fi
    
    case "$block_action" in
        "BLOCK")
            setDeviceWANAccess "$device_name" "$device_ip" "1" "Internet blocking"
            ;;
        "UNBLOCK")
            setDeviceWANAccess "$device_name" "$device_ip" "0" "Internet unblocking"
            ;;
        *)
            echo "ERROR: Invalid action: $block_action"
            return 1
            ;;
    esac
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION to readout misc from data.lua ------------------------------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

LUAmisc(){
	# Get the a valid SID
	getSID

	overview=$(wget -O - --post-data "xhr=1&sid=$SID&page=overview&xhrId=first&noMenuRef=1" "http://$BoxIP/data.lua" 2>/dev/null)

	# This could be extended in the future to also get other information
	if [ "$option2" == "totalConnectionsWLAN" ]; then
		# - not working on all machines - maybe linked to different jq versions - Works with 1.7 but not with 1.5 and 1.6
		# totalConnectionsWLAN=$(wget -O - --post-data "xhr=1&sid=$SID&page=overview&xhrId=first&noMenuRef=1" "http://$BoxIP/data.lua" 2>/dev/null | jq '.data.net.devices.[] | select(.type=="wlan" ) | length' | wc -l)
		
		totalConnectionsWLAN2G=$(grep -ow '"desc":"2,4 GHz"' <<< $overview | wc -l)
		totalConnectionsWLAN5G=$(grep -ow '"desc":"5 GHz"' <<< $overview | wc -l)
		totalConnectionsWLANguest=$(grep -ow '"guest":true,"online"' <<< $overview | wc -l)
		echo "2,4G WLAN: $totalConnectionsWLAN2G"
		echo "5G WLAN: $totalConnectionsWLAN5G"
		echo "Guest WLAN: $totalConnectionsWLANguest"
	elif [ "$option2" == "totalConnectionsWLAN2G" ]; then
		totalConnectionsWLAN2G=$(grep -ow '"desc":"2,4 GHz"' <<< $overview | wc -l)
		echo $totalConnectionsWLAN2G
	elif [ "$option2" == "totalConnectionsWLAN5G" ]; then
		totalConnectionsWLAN5G=$(grep -ow '"desc":"5 GHz"' <<< $overview | wc -l)
		echo $totalConnectionsWLAN5G
	elif [ "$option2" == "totalConnectionsWLANguest" ]; then
		totalConnectionsWLANguest=$(grep -ow '"guest":true,"online"' <<< $overview | wc -l)
		echo $totalConnectionsWLANguest
	elif [ "$option2" == "totalConnectionsLAN" ]; then
		# - not working on all machines - maybe linked to different jq versions - Works with 1.7 but not with 1.5 and 1.6
		# totalConnectionsLAN=$(wget -O - --post-data "xhr=1&sid=$SID&page=overview&xhrId=first&noMenuRef=1" "http://$BoxIP/data.lua" 2>/dev/null | jq '.data.net.devices.[] | select(.type=="lan" ) | length' | wc -l)
		
		totalConnectionsLAN=$(echo $overview | grep -ow '"type":"lan"' | wc -l)
		echo $totalConnectionsLAN
	fi

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION ReadEventLog - TR-064 Protocol ------------------------------ ###
### ----------------- query.lua does not return the event log anymore since FRITZ!OS 8.25 --------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Reads the log from stdin and prints one entry per line, oldest entry first. Supported formats:
#   - Event list of X_AVM-DE_GetDeviceLogPath (<date>, <time> and <msg> per entry)
#   - SOAP response of GetDeviceLog (one entry per line in <NewDeviceLog>)
formatEventLog() {
	# The text contains names chosen by devices in the network (incl. guests), so it can't be trusted:
	#   - Control characters are removed, otherwise they could send escape sequences to the terminal
	#   - Entries are split before decoding and entities like &#10; are not decoded, otherwise
	#     a device name could fake additional entries
	LC_ALL=C tr -d '\000-\011\013-\037\177' | \
	LC_ALL=C sed $'s/\xc2[\x80-\x9f]/?/g' | \
	LC_ALL=C awk '
		function value(tag,   start, end) {
			start = index($0, "<" tag ">") + length(tag) + 2
			end = index($0, "</" tag ">")
			return substr($0, start, end - start)
		}
		!found && !message && /<date>/ { date = value("date") }
		!found && !message && /<time>/ { time = value("time") }
		!found && !message && (start = index($0, "<msg>")) { message = 1; text = ""; $0 = substr($0, start + length("<msg>")) }
		message {
			end = index($0, "</msg>")
			if (end) $0 = substr($0, 1, end - 1)
			text = text (text == "" ? "" : " ") $0
			if (end) { entries[++n] = date " " time " " text; message = 0 }
			next
		}
		!found && (start = index($0, "<NewDeviceLog>")) { found = 1; $0 = substr($0, start + length("<NewDeviceLog>")) }
		found {
			end = index($0, "</NewDeviceLog>")
			if (end) $0 = substr($0, 1, end - 1)
			if ($0 ~ /[^ ]/) entries[++n] = $0
			if (end) exit
		}
		END {
			for (i = n; i > 0; i--) {
				entry = entries[i]
				gsub(/&lt;/, "<", entry); gsub(/&gt;/, ">", entry)
				gsub(/&quot;|&#34;/, "\"", entry); gsub(/&apos;|&#39;/, "\047", entry)
				gsub(/&amp;/, "\\&", entry) # Has to be the last one
				print entry
			}
		}'
}

# Sends an action without parameters to the DeviceInfo service
deviceInfoRequest() {
	local uri="urn:dslforum-org:service:DeviceInfo:1"
	soap_request "/upnp/control/deviceinfo" "$uri" "$1" "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$1 xmlns:u='$uri'></u:$1></s:Body></s:Envelope>"
}

ReadEventLog() {
	local path response log

	# Returns the path to the complete log, e.g. /devicelog.lua?sid=...
	path=$(deviceInfoRequest "X_AVM-DE_GetDeviceLogPath" | sed -n 's/.*<NewDeviceLogPath>\(.*\)<\/NewDeviceLogPath>.*/\1/p' | sed 's/&amp;/\&/g')
	if [ -n "$path" ]; then
		response=$(curl -s -m 25 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$path")
	fi

	# Fallback for devices without this action. Some devices only return the latest entry here.
	if [[ "$response" != *"<DeviceLog"* ]]; then
		response=$(deviceInfoRequest "GetDeviceLog")
	fi

	if [[ "$response" != *"<DeviceLog"* ]] && [[ "$response" != *"<NewDeviceLog"* ]]; then
		echo "Error: The event log could not be read. Please check the IP address, username and password." >&2
		return 1
	fi

	log=$(formatEventLog <<< "$response")

	echo "Event Log of FritzBox:"
	if [ -n "$log" ]; then echo "$log"; else echo "(no entries)"; fi
}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------- FUNCTION to reset the event log via data.lua --------------------------- ###
### ----------------------------- Here the TR-064 protocol cannot be used. ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------------------- AHA-HTTP-Interface ----------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

LUAmisc_Log(){
	
	# Get the a valid SID
	getSID

	# This could be extended in the future to also get other information
	if [ "$option2" == "ResetLog" ]; then
		reset=$(curl -s "http://$BoxIP/data.lua" --compressed --data "xhr=1&sid=$SID&lang=de&page=log&xhrId=del&del=1&useajax=1&no_sidrenew=")
		
		if [[ "$reset" == *"Ereignisse wurden gelöscht"* ]]; then
			echo "The event log was successfully resetted."
		else
			echo "The event log was not resetted."
		fi
	fi

	# Logout the "used" SID
	wget -O - "http://$BoxIP/home/home.lua?sid=$SID&logout=1" &>/dev/null
}


### ----------------------------------------------------------------------------------------------------- ###
### -------------------------------- FUNCTION readout - TR-064 Protocol --------------------------------- ###
### -- General function for sending the SOAP request via TR-064 Protocol - called from other functions -- ###
### ----------------------------------------------------------------------------------------------------- ###

readout() {

		# Before performing the readout, check if the action is available
		if verify_action_availability "$location" "$uri" "$action"; then
			curlOutput1=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep "<New" | awk -F"</" '{print $1}' |sed -En "s/<(.*)>(.*)/\1 \2/p")
			echo "$curlOutput1"
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
		fi
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------ FUNCTION check if action available - TR-064 Protocol ----------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Function to verify if an action is available
verify_action_availability() {
    local location=$1
    local uri=$2
    local action=$3

    # Try tr64desc.xml first, then igddesc.xml for IGD services
    local desc_files=("tr64desc.xml" "igddesc.xml")
    local scpd_url=""
    
    for desc_file in "${desc_files[@]}"; do
        # Retrieve description XML
        desc_xml=$(curl -s "http://$BoxIP:49000/$desc_file")
        if [ -z "$desc_xml" ]; then
            continue
        fi

        # Temporary file for the XML data
        temp_file=$(mktemp)
        echo "$desc_xml" > "$temp_file"

        # Find the SCPD URL
        scpd_url=$(xmlstarlet sel -t -m "//*[local-name()='service']" \
            -if "./*[local-name()='controlURL'][text()='$location']" \
            -v "./*[local-name()='SCPDURL']" -n "$temp_file" | head -n 1)

        rm "$temp_file"
        
        # If found, break out of loop
        if [ -n "$scpd_url" ]; then
            break
        fi
    done

    if [ -z "$scpd_url" ]; then
        echo "Error: No SCPD URL found for the provided controlURL ($location)."
        return 1
    fi

    # Retrieve SCPD data
    scpd_data=$(curl -s "http://$BoxIP:49000$scpd_url")
    if [ -z "$scpd_data" ]; then
        echo "Error: SCPD data could not be retrieved for the URL ($scpd_url)."
        return 1
    fi

    # Temporary file for the SCPD data
    scpd_file=$(mktemp)
    echo "$scpd_data" > "$scpd_file"

    # Check if the action is available
    available_action=$(xmlstarlet sel -t -m "//*[local-name()='action']" \
        -if "./*[local-name()='name'][text()='$action']" \
        -v "./*[local-name()='name']" -n "$scpd_file" | head -n 1)

    rm "$scpd_file"

    if [ -n "$available_action" ]; then
        # echo "Action '$action' is available for the service '$uri'."
        return 0
    else
        echo "Error: Action '$action' is not available for the service '$uri'."
        return 1
    fi
}


### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION UPNPMetaData - TR-064 Protocol ------------------------------ ###
### ----------------------------------------------------------------------------------------------------- ###

UPNPMetaData(){
		location="/tr64desc.xml"

		if [ "$option2" = "STATE" ]; then curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location"
	else curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" >"$DIRECTORY/$option2"
		fi
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION IGDMetaData - TR-064 Protocol ------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

IGDMetaData(){
		location="/igddesc.xml"

		if [ "$option2" = "STATE" ]; then curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location"
	else curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" >"$DIRECTORY/$option2"
		fi
}

### ----------------------------------------------------------------------------------------------------- ###
### ---- FUNCTION getWLANGUESTNum returns WLAN-Guest service number (if available) - TR-064 Protocol ---- ###
### ----------------------------------------------------------------------------------------------------- ###

getWLANGUESTNum() {
    for wlanNum in {2..4}; do
        location="/upnp/control/wlanconfig$wlanNum"
        uri="urn:dslforum-org:service:WLANConfiguration:$wlanNum"
        action="X_AVM-DE_GetWLANExtInfo"

		# Check availability of the defined action
		if verify_action_availability "$location" "$uri" "$action"; then
			# Hier die tatsächliche Funktion aufrufen, wenn die Aktion verfügbar ist
			wlanType=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewX_AVM-DE_APType | awk -F">" '{print $2}' | awk -F"<" '{print $1}')

			if [ "$wlanType" = "guest" ]; then
				echo $wlanNum
				break
			fi
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
		fi
    done
}

### ----------------------------------------------------------------------------------------------------- ###
### ----------------------- FUNCTION showChannelWidth - Channel width of a WiFi band --------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Arguments: number of the WLAN service, band (24ghz, 5ghz or 6ghz), channel, number of connected devices
# NewChannelWidth(MHz)      maximum width set in the box for this channel (web interface)
# NewChannelWidthInUseMHz   widest connection of the devices currently connected to this WLAN (TR-064)
showChannelWidth() {
	local wlanNum="$1" band="$2" channel="$3" associations="$4"
	local configured="" inUse=0 width index

	if ! command -v jq &> /dev/null; then
		echo "Warning: jq is not installed on this machine, NewChannelWidth cannot be determined." >&2
	else
		[ -z "$SID" ] && getSID >&2
		# Without separate bands (older FRITZ!OS) the width is only used if it is unambiguous
		configured=$(dataLuaRequest "chan" "xhrId=all" | jq -r --arg band "$band" --arg channel "$channel" '
			def widths: map(.channelwidth? // empty | tonumber? // empty);
			.data as $data
			| [$data[$band]?.channels[]?] as $channels
			| ($channels | map(select((.value | tostring) == $channel)) | widths) as $current
			| if ($current | length) > 0 then $current | max
			  elif ($channels | widths | length) > 0 then $channels | widths | max
			  elif ($data | has("24ghz") or has("5ghz") or has("6ghz")) then empty
			  else [$data | .. | objects] | widths | unique | if length == 1 then .[0] else empty end
			  end' 2>/dev/null)
		logoutSID

		if [ -n "$configured" ]; then
			echo "NewChannelWidth $configured"
			echo "NewChannelWidthMHz $configured"
		else
			echo "Warning: The Fritz!Box did not report a channel width for this WiFi band." >&2
		fi
	fi

	# Older FRITZ!OS versions do not report the width of a connection, the loop ends after the first device then
	for ((index = 0; index < ${associations:-0}; index++)); do
		width=$(tr064Request "/upnp/control/wlanconfig$wlanNum" "urn:dslforum-org:service:WLANConfiguration:$wlanNum" "GetGenericAssociatedDeviceInfo" \
			"<NewAssociatedDeviceIndex>$index</NewAssociatedDeviceIndex>" | sed -n 's/.*<NewX_AVM-DE_ChannelWidth>\([0-9][0-9]*\)<.*/\1/p')
		[ -z "$width" ] && break
		[ "$width" -gt "$inUse" ] && inUse="$width"
	done
	[ "$inUse" -gt 0 ] && echo "NewChannelWidthInUseMHz $inUse"
	return 0
}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------- FUNCTION WLANbandStatistics for one WLAN service - TR-064 Protocol ------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Arguments: number of the WLAN service, GHz to assume if the box does not report the frequency band
WLANbandStatistics() {
		local wlanNum="$1" ghz="$2" associations channel band
		location="/upnp/control/wlanconfig$wlanNum"
		uri="urn:dslforum-org:service:WLANConfiguration:$wlanNum"
		action='GetStatistics'

		readout

		action='GetTotalAssociations'
		curlOutput1=""

		readout
		associations=$(awk '$1 == "NewTotalAssociations" {print $2 + 0}' <<< "$curlOutput1")

		action='GetInfo'
		curlOutput1=""

		readout
		channel=$(awk '$1 == "NewChannel" {print $2 + 0}' <<< "$curlOutput1")
		case "$(awk '$1 == "NewX_AVM-DE_FrequencyBand" {print $2}' <<< "$curlOutput1")" in
			2400*) ghz="2.4" ;;
			5000*) ghz="5" ;;
			6000*) ghz="6" ;;
		esac
		case "$ghz" in
			2.4) band="24ghz" ;;
			*) band="${ghz}ghz" ;;
		esac

		showChannelWidth "$wlanNum" "$band" "$channel" "$associations"

		echo "NewGHz $ghz"
}

### ----------------------------------------------------------------------------------------------------- ###
### ----------------------- FUNCTION WLANstatistics for 2.4 Ghz - TR-064 Protocol ----------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

WLANstatistics() {
		WLANbandStatistics 1 2.4
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------ FUNCTION WLANstatistics for 5 Ghz - Channel 1 - TR-064 Protocol ------------------ ###
### ----------------------------------------------------------------------------------------------------- ###

WLAN5statistics() {
		WLANbandStatistics 2 5
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------ FUNCTION WLANstatistics for the 3rd WLAN (5 Ghz Channel 2 or 6 Ghz) - TR-064 ------------ ###
### ----------------------------------------------------------------------------------------------------- ###

WLAN5statistics_ch2() {
		WLANbandStatistics 3 5
}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------- FUNCTION WLANstatistics for Guest Network - TR-064 Protocol -------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

WLANGUESTstatistics() {
		wlanNum=$(getWLANGUESTNum)
		if [ -z "$wlanNum" ]; then
			echo "Guest Network not available"
		else
			location="/upnp/control/wlanconfig$wlanNum"
			uri="urn:dslforum-org:service:WLANConfiguration:$wlanNum"
			action='GetStatistics'

			readout

			action='GetTotalAssociations'

			readout

			action='GetInfo'

			readout
		fi
}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------- FUNCTION WLANclients - Overview of connected WiFi clients (Issue #70) -------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Lists the connected clients of a WLAN, the weakest signal first
# Parameter: WLAN (all), WLAN_2G, WLAN_5G, WLAN_5G_CH2 or WLAN_GUEST
WLANclients() {
	local filter="$1" num index wlanLocation wlanService info type channel ghz count client clients=""

	requireProfileTools || return 1

	for num in 1 2 3 4; do
		case "$filter" in
			WLAN_2G) [ "$num" = 1 ] || continue ;;
			WLAN_5G) [ "$num" = 2 ] || continue ;;
			WLAN_5G_CH2) [ "$num" = 3 ] || continue ;;
		esac
		wlanLocation="/upnp/control/wlanconfig$num"
		wlanService="urn:dslforum-org:service:WLANConfiguration:$num"

		# The number of WLAN services depends on the model
		info=$(tr064Request "$wlanLocation" "$wlanService" "GetInfo" | xmlstarlet sel -T -t -m "//NewChannel" -v "." -o " " -v "../NewX_AVM-DE_FrequencyBand" 2>/dev/null)
		if [ -z "$info" ]; then
			[ "$num" = 1 ] && echo "Error: The WiFi data could not be read. Please check the IP address, username and password." >&2 && return 1
			continue
		fi
		type=$(tr064Request "$wlanLocation" "$wlanService" "X_AVM-DE_GetWLANExtInfo" | xmlstarlet sel -T -t -v "//NewX_AVM-DE_APType" 2>/dev/null)
		if [ "$type" = "guest" ]; then
			[ "$filter" = "WLAN" ] || [ "$filter" = "WLAN_GUEST" ] || continue
		else
			[ "$filter" = "WLAN_GUEST" ] && continue
		fi

		# Older FRITZ!OS versions do not report the frequency band
		channel="${info%% *}"
		case "${info#* }" in
			2400) ghz="2.4 GHz" ;;
			5000) ghz="5 GHz" ;;
			6000) ghz="6 GHz" ;;
			*) [ "$channel" -gt 14 ] 2>/dev/null && ghz="5 GHz" || ghz="2.4 GHz" ;;
		esac
		[ "$type" = "guest" ] && ghz="$ghz Guest"

		count=$(tr064Request "$wlanLocation" "$wlanService" "GetTotalAssociations" | xmlstarlet sel -T -t -v "//NewTotalAssociations" 2>/dev/null)
		for ((index = 0; index < ${count:-0}; index++)); do
			# Empty if the client has disconnected in the meantime
			client=$(tr064Request "$wlanLocation" "$wlanService" "GetGenericAssociatedDeviceInfo" "<NewAssociatedDeviceIndex>$index</NewAssociatedDeviceIndex>" | \
				xmlstarlet sel -T -t -m "//NewAssociatedDeviceMACAddress" \
				-v "normalize-space(.)" -o $'\t' \
				-v "normalize-space(../NewAssociatedDeviceIPAddress)" -o $'\t' \
				-v "normalize-space(../NewX_AVM-DE_SignalStrength)" -o $'\t' \
				-v "normalize-space(../NewX_AVM-DE_Speed)" -o $'\t' \
				-v "normalize-space(../NewX_AVM-DE_ChannelWidth)" 2>/dev/null | toFields)
			[ -n "$client" ] && clients+="$client$FS_CHAR$ghz$FS_CHAR$channel"$'\n'
		done
	done

	if [ -z "$clients" ]; then
		echo "No connected WiFi clients found."
		return 0
	fi

	loadDevices || echo "Warning: The device names could not be read." >&2
	logoutSID

	{
		echo "Device Name|MAC Address|IP Address|WLAN|Channel|Signal|Speed|Width" | tr '|' '\037'
		{ echo "$DEVICES"; echo "--"; printf '%s' "$clients"; } | awk -F "$FS_CHAR" -v OFS="$FS_CHAR" '
			!clients && $0 == "--" { clients = 1; next }
			!clients {
				names["mac" toupper($3)] = $2
				if ($4 != "" && $6 == "1") names["ip" $4] = $2
				next
			}
			{
				# Repeaters can use another MAC address for WiFi than in the host list
				name = names["mac" toupper($1)]
				if (name == "" && $2 != "") name = names["ip" $2]
				# Clients without a reported signal strength are listed last
				print ($3 == "" ? 999 : $3), (name == "" ? "N/A" : name), $1, ($2 == "" ? "N/A" : $2), $6, $7, \
					($3 == "" ? "N/A" : $3 " %"), ($4 == "" ? "N/A" : $4 " Mbit/s"), (($5 == "" || $5 == "0") ? "N/A" : $5 " MHz")
			}' | sort -n | cut -d "$FS_CHAR" -f 2-
	} | printTable
	echo ""
	echo "Connected WiFi clients: $(printf '%s' "$clients" | grep -c .)"
}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------------------- FUNCTION LANcount - TR-064 Protocol -------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###


LANcount() {
	# TR-064 service information
	SERVICE="urn:dslforum-org:service:Hosts:1"
	CONTROL_URL="/upnp/control/hosts"

	if verify_action_availability "$CONTROL_URL" "$SERVICE" "GetHostNumberOfEntries"; then
		# Do nothing but continue script execution
		:
	else
		echo "Action '$action' cannot be executed, because it seems to be not available."
		echo "You can try with 'fritzBoxShell.sh ACTIONS' to get a list of available services and actions."
		return
	fi

	total_hosts=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$CONTROL_URL" \
		-H 'Content-Type: text/xml; charset="utf-8"' \
		-H "SoapAction:$SERVICE#GetHostNumberOfEntries" \
		-d "<?xml version='1.0' encoding='utf-8'?>
		<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
		<s:Body>
			<u:GetHostNumberOfEntries xmlns:u='$SERVICE'></u:GetHostNumberOfEntries>
		</s:Body>
		</s:Envelope>" | grep NewHostNumberOfEntries | awk -F">" '{print $2}' | awk -F"<" '{print $1}')

	# Check if total_hosts has a valid numerical value
	if [[ "$total_hosts" =~ ^[0-9]+$ ]]; then
		if [ "$total_hosts" -gt 0 ]; then
			# Maximal parallel processes
			max_parallel=10
			pids=()  # Array for process IDs

			# Loop through all hosts and query them in parallel
			for ((i=0; i<total_hosts; i++)); do
				# Query the interface for each device
				(
					interface_type=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$CONTROL_URL" \
						-H "Content-Type: text/xml; charset=\"utf-8\"" \
						-H "SoapAction:$SERVICE#GetGenericHostEntry" \
						-d "<?xml version=\"1.0\" encoding=\"utf-8\"?>
						<s:Envelope s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\" xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\">
							<s:Body>
								<u:GetGenericHostEntry xmlns:u=\"$SERVICE\"><NewIndex>$i</NewIndex></u:GetGenericHostEntry>
							</s:Body>
						</s:Envelope>" | grep NewInterfaceType | awk -F">" '{print $2}' | awk -F"<" '{print $1}')

					if [[ "$interface_type" == "Ethernet" ]]; then
						# Count Ethernet connections
						echo 1 >> /tmp/ethernet_count.tmp
					fi
				) &

				# Store process IDs
				pids+=($!)

				# If the number of background processes reaches the limit, we wait for the first process
				if (( ${#pids[@]} >= max_parallel )); then
					# Wait for one of the running processes
					wait "${pids[0]}"
					# Remove the first process from the array
					pids=("${pids[@]:1}")
				fi
			done

			wait

			# Sum of Ethernet connections
			if [[ -s /tmp/ethernet_count.tmp ]]; then
				ethernet_count=$(wc -l < /tmp/ethernet_count.tmp | awk '{print $1}')
			else
				ethernet_count=0
			fi

			# Print result
			echo "NumberOfEthernetConnections: $ethernet_count"

			# Delete temporary file if it exists
			if [[ -e /tmp/ethernet_count.tmp ]]; then
				rm /tmp/ethernet_count.tmp
			fi
		else
			echo "NumberOfEthernetConnections: 0"
		fi
	else
		echo "Error: Unable to determine the total number of hosts. Check your connection or credentials."
		return
	fi
}


### ----------------------------------------------------------------------------------------------------- ###
### ----------------------------- FUNCTION TR064_actions - TR-064 Protocol ------------------------------ ###
### ---- This function allows to go through all available services and actions on your Fritz device ----- ###
### ---------- After selecting the service and action you can launch teh according SOAP call ------------ ###
### ----------------------------------------------------------------------------------------------------- ###


TR064_actions() {
    echo "Extracting services from both TR-064 and IGD protocols..."
    echo "==========================================================="

    # Collect services from both tr64desc.xml and igddesc.xml
    local all_services=""
    local service_sources=""
    local desc_files=("tr64desc.xml" "igddesc.xml")
    
    for desc_file in "${desc_files[@]}"; do
        # URL to the XML document
        XML_URL="http://$BoxIP:49000/$desc_file"

        # Retrieve XML data with curl
        xml_data=$(curl -s "$XML_URL")
        
        if [ -n "$xml_data" ]; then
            # Save the XML data to a temporary file
            temp_file=$(mktemp)
            echo "$xml_data" > "$temp_file"

            # Use XMLStarlet to extract the service data
            services=$(xmlstarlet sel -t -m "//*[local-name()='service']" \
                -v "concat(./*[local-name()='SCPDURL'], ' | ', ./*[local-name()='serviceType'], ' | ', ./*[local-name()='controlURL'])" -n "$temp_file")

            rm "$temp_file"
            
            # Append to all_services with source information
            if [ -n "$services" ]; then
                # Add source info to each service line
                local source_tag=""
                if [ "$desc_file" = "tr64desc.xml" ]; then
                    source_tag="[TR-064]"
                else
                    source_tag="[IGD]   "
                fi
                
                # Add source tag to each line
                local tagged_services=$(echo "$services" | sed "s/^/$source_tag /")
                
                if [ -n "$all_services" ]; then
                    all_services="$all_services"$'\n'"$tagged_services"
                else
                    all_services="$tagged_services"
                fi
            fi
        fi
    done
    
    # Use all_services instead of services
    services="$all_services"

    if [ -z "$services" ]; then
        echo "No services found!"
        return
    fi

    echo
    echo "Available Services:"
    echo "==================="
    printf "%-4s %-8s %-25s %-45s %s\n" "No." "Source" "SCPD File" "Service Type" "Control URL"
    echo "----+--------+-------------------------+---------------------------------------------+---------------------------"
    
    local counter=1
    while IFS= read -r line; do
        if [ -n "$line" ]; then
            # Extract source tag
            source=$(echo "$line" | cut -d' ' -f1)
            # Extract the rest without source tag
            rest=$(echo "$line" | cut -d' ' -f2-)
            
            # Parse the service data
            scpd_url=$(echo "$rest" | cut -d'|' -f1 | xargs)
            service_type=$(echo "$rest" | cut -d'|' -f2 | xargs)
            control_url=$(echo "$rest" | cut -d'|' -f3 | xargs)
            
            # Truncate long service types for better display
            if [ ${#service_type} -gt 43 ]; then
                service_type="${service_type:0:40}..."
            fi
            
            printf "%-4d %-8s %-25s %-45s %s\n" "$counter" "$source" "$scpd_url" "$service_type" "$control_url"
            counter=$((counter + 1))
        fi
    done <<< "$services"

    echo
    echo "Please enter the number of the desired service or type 'exit' to quit:"
    read -r service_number

    # Exit if the user types "exit"
    if [ "$service_number" == "exit" ]; then
        echo "Exiting..."
        return
    fi

    selected_service=$(echo "$services" | sed -n "${service_number}p")
    if [ -z "$selected_service" ]; then
        echo "Invalid selection!"
        return
    fi

    # Debugging: Print the selected service data
    echo
    echo "Selected service: $selected_service"

    # Extract source tag and remove it from the line
    source_tag=$(echo "$selected_service" | cut -d' ' -f1)
    service_data=$(echo "$selected_service" | cut -d' ' -f2-)

    # Extract individual fields from the cleaned service data
    scpd_url=$(echo "$service_data" | cut -d '|' -f 1 | xargs)
    service_type=$(echo "$service_data" | cut -d '|' -f 2 | xargs)
    control_url=$(echo "$service_data" | cut -d '|' -f 3 | xargs)

    echo "controlURL: $control_url"
    echo "serviceType: $service_type"

    # Retrieve SCPD data
    scpd_data=$(curl -s "http://$BoxIP:49000$scpd_url")
    if [ -z "$scpd_data" ]; then
        echo "Error retrieving SCPD data!"
        return
    fi

    scpd_file=$(mktemp)
    echo "$scpd_data" > "$scpd_file"

    echo "----------------------------------------------------------"
    echo "Available actions for the service:"
    actions=$(xmlstarlet sel -t -m "//*[local-name()='action']" -v "concat(./*[local-name()='name'], '')" -n "$scpd_file")
    echo "$actions" | nl -w 2 -s '. '

    echo
    echo "Please enter the number of the desired action or type 'exit' to quit:"
    read -r action_number

    # Exit if the user types "exit"
    if [ "$action_number" == "exit" ]; then
        echo "Exiting..."
        return
    fi

    selected_action=$(echo "$actions" | sed -n "${action_number}p")
    if [ -z "$selected_action" ]; then
        echo "Invalid selection!"
        return
    fi

	# Retrieve and display all arguments (both 'in' and 'out' directions)
    all_arguments=$(xmlstarlet sel -t -m "//*[local-name()='action']/*[local-name()='name' and text()='$selected_action']/../*[local-name()='argumentList']/*[local-name()='argument']" \
        -v "concat(./*[local-name()='name'], ' (', ./*[local-name()='direction'], ')')" -n "$scpd_file")

    echo
    echo "Available arguments for action '$selected_action':"
    echo "$all_arguments"

    # Retrieve arguments with Direction=in
    in_arguments=$(xmlstarlet sel -t -m "//*[local-name()='action']/*[local-name()='name' and text()='$selected_action']/../*[local-name()='argumentList']/*[local-name()='argument']" \
        -v "concat(./*[local-name()='name'], ' (', ./*[local-name()='direction'], ')')" -n "$scpd_file" | grep "(in)")

    # Verwende normale Arrays statt assoziativen Arrays
    inputs=()

    if [ -n "$in_arguments" ]; then
        echo "The action requires input values for the following arguments:"

        # Extract only the names of arguments with direction 'in'
        in_argument_names=$(xmlstarlet sel -t \
            -m "//*[local-name()='action']/*[local-name()='name' and text()='$selected_action']/../*[local-name()='argumentList']/*[local-name()='argument'][./*[local-name()='direction']='in']" \
            -v "./*[local-name()='name']" -n "$scpd_file")

        if [ -z "$in_argument_names" ]; then
            echo "Error: No input arguments could be extracted. Please check the SCPD data."
            return 1
        fi

        in_argument_names=$(echo "$in_argument_names" | xargs)  # Trim whitespace

        # Debugging: Print argument names to see their format
        echo "Extracted input argument names:"
        echo "$in_argument_names"

        # Prompt user for input values for each argument
        for arg_name in $in_argument_names; do
            if [ -n "$arg_name" ]; then
                echo -n "Please enter a value for $arg_name: "
                read -r value
                inputs+=("$arg_name=$value")  # Store the value in the array
            fi
        done
    else
        echo "No input arguments are required for this action."
    fi

    echo "Starting SOAP call..."
    echo
    echo "controlURL: $control_url"
    echo "serviceType: $service_type"
    echo "selectedAction: $selected_action"
    echo

    # Build the SOAP body
    soap_body="<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>"
    soap_body+="<s:Body><u:$selected_action xmlns:u='$service_type'>"

    # Iteriere über alle Argumente und füge sie korrekt hinzu
    for input in "${inputs[@]}"; do
        # Extrahiere den Argumentnamen und den Wert
        arg_name=$(echo "$input" | cut -d '=' -f 1)
        value=$(echo "$input" | cut -d '=' -f 2)

        soap_body+="<$arg_name>$value</$arg_name>"
    done

    soap_body+="</u:$selected_action></s:Body></s:Envelope>"

    # Perform the SOAP call
    curl_output=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$control_url" \
        -H 'Content-Type: text/xml; charset="utf-8"' \
        -H "SoapAction:$service_type#$selected_action" \
        -d "$soap_body")

    # Output SOAP response
    echo
    echo "SOAP Response:"
    echo "$curl_output"

	rm "$scpd_file"
}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------------------- FUNCTION LANstate - TR-064 Protocol -------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

LANstate() {
		location="/upnp/control/lanethernetifcfg"
		uri="urn:dslforum-org:service:LANEthernetInterfaceConfig:1"
		action='GetStatistics'

		readout
}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------------------- FUNCTION DSLstate - TR-064 Protocol -------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

DSLstate() {
		location="/upnp/control/wandslifconfig1"
		uri="urn:dslforum-org:service:WANDSLInterfaceConfig:1"
		action='GetInfo'

		readout

}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------------------- FUNCTION WANstate - TR-064 Protocol -------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

WANstate() {
		location="/upnp/control/wancommonifconfig1"
		uri="urn:dslforum-org:service:WANCommonInterfaceConfig:1"
		action='GetTotalBytesReceived'

		readout

		action='GetTotalBytesSent'

		readout

		action='GetTotalPacketsReceived'

		readout

		action='GetTotalPacketsSent'

		readout

		action='GetCommonLinkProperties'

		readout

		#action='GetInfo'

		#readout

}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------------------- FUNCTION WANreconnect - TR-064 Protocol -------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

WANreconnect() {

    # Try both service endpoints for backward compatibility
    # Method 1: DSL Forum standard (newer firmware)
    location1="/upnp/control/wanipconnection1"
    uri1="urn:dslforum-org:service:WANIPConnection:1"
    
    # Method 2: UPnP IGD standard (older firmware)
    location2="/igdupnp/control/WANIPConn1"
    uri2="urn:schemas-upnp-org:service:WANIPConnection:1"

    # Determine which service to use
    location=""
    uri=""
    service_method=""

    # Test Method 1 first (DSL Forum standard)
    if verify_action_availability "$location1" "$uri1" "GetExternalIPAddress" >/dev/null 2>&1; then
        location="$location1"
        uri="$uri1"
        service_method="DSL Forum standard"
        echo "Using DSL Forum standard service endpoint"
    # Fallback to Method 2 (UPnP IGD standard)
    elif verify_action_availability "$location2" "$uri2" "GetExternalIPAddress" >/dev/null 2>&1; then
        location="$location2"
        uri="$uri2"
        service_method="UPnP IGD standard"
        echo "Using UPnP IGD standard service endpoint (legacy)"
    else
        echo "Error: No compatible WAN IP Connection service found."
        echo "Neither DSL Forum nor UPnP IGD standard endpoints are available."
        echo "You can try with 'fritzBoxShell.sh ACTIONS' to get a list of available services and actions."
        return 1
    fi

    #Display IP Address before reconnect
    action='GetExternalIPAddress'
    echo "Getting current IP address using $service_method..."
    readout

    # Perform the reconnection
    action='ForceTermination'

    if verify_action_availability "$location" "$uri" "$action" >/dev/null 2>&1; then
        echo ""
        echo "WAN RECONNECT initiated using $service_method - Waiting for new IP... (30 seconds)"

        curl -k -m 25 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?> <s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'> <s:Body> <u:$action xmlns:u='$uri' /> </s:Body> </s:Envelope>" &>/dev/null

        sleep 30

        echo ""
        echo "FINISHED. Find new IP Address below:"

        #Display IP Address after reconnect
        action='GetExternalIPAddress'
        readout
    else
        echo "Action '$action' cannot be executed, because it seems to be not available."
        echo "You can try with 'fritzBoxShell.sh ACTIONS' to get a list of available services and actions."
        return 1
    fi

}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------- FUNCTION WANDSLLINKstate - TR-064 Protocol ----------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

WANDSLLINKstate() {
		location="/upnp/control/wandsllinkconfig1"
		uri="urn:dslforum-org:service:WANDSLLinkConfig:1"
		action='GetStatistics'

		readout

}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION IGDWANstate - TR-064 Protocol ------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

IGDWANstate() {
		location="/igdupnp/control/WANCommonIFC1"
		uri="urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1"
		action='GetAddonInfos'

		readout

}

### ----------------------------------------------------------------------------------------------------- ###
### ---------------------------- FUNCTION IGDDSLLINKstate - TR-064 Protocol ----------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

IGDDSLLINKstate() {
		location="/igdupnp/control/WANDSLLinkC1"
		uri="urn:schemas-upnp-org:service:WANDSLLinkConfig:1"
		action='GetDSLLinkInfo'

		readout

		action='GetAutoConfig'

		readout

		action='GetModulationType'

		readout

		action='GetDestinationAddress'

		readout

		action='GetATMEncapsulation'

		readout

		action='GetFCSPreserved'

		readout

}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION IGDIPstate - TR-064 Protocol -------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

IGDIPstate() {
		# Use the IGD location - works in both older and newer FritzOS versions
		location="/igdupnp/control/WANIPConn1"
		uri="urn:schemas-upnp-org:service:WANIPConnection:1"

		action='GetConnectionTypeInfo'

		readout

		action='GetAutoDisconnectTime'

		readout

		action='GetIdleDisconnectTime'

		readout

		action='GetStatusInfo'

		readout

		action='GetNATRSIPStatus'

		readout

		action='GetExternalIPAddress'

		readout

		action='X_AVM_DE_GetExternalIPv6Address'

		readout

		action='X_AVM_DE_GetIPv6Prefix'

		readout

		action='X_AVM_DE_GetDNSServer'

		readout

		action='X_AVM_DE_GetIPv6DNSServer'

		readout

}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION Deviceinfo - TR-064 Protocol -------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

Deviceinfo() {
		location="/upnp/control/deviceinfo"
		uri="urn:dslforum-org:service:DeviceInfo:1"
		action='GetInfo'

		readout

}

### ----------------------------------------------------------------------------------------------------- ###
### --------------------------------- FUNCTION TAM - TR-064 Protocol ------------------------------------ ###
### -- Function to switch ON or OFF the answering machine and getting info about the answering machine -- ###
### ----------------------------------------------------------------------------------------------------- ###

TAM() {
		location="/upnp/control/x_tam"
		uri="urn:dslforum-org:service:X_AVM-DE_TAM:1"

		if [ "$option3" = "GetInfo" ]; then
			action='GetInfo'

			if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi
			
			curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" \
			-H 'Content-Type: text/xml; charset="utf-8"' \
			-H "SoapAction:$uri#$action" \
			-d "<?xml version='1.0' encoding='utf-8'?>
				<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
					<s:Body>
						<u:$action xmlns:u='$uri'>
							<NewIndex>$option2</NewIndex>
						</u:$action>
					</s:Body>
				</s:Envelope>" | grep "<New" | awk -F"</" '{print $1}' |sed -En "s/<(.*)>(.*)/\1 \2/p"

		# Switch ON the TAM
	elif [ "$option3" = "ON" ]; then
			action='SetEnable'

			if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi

			curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" \
			-H 'Content-Type: text/xml; charset="utf-8"' \
			-H "SoapAction:$uri#$action" \
			-d "<?xml version='1.0' encoding='utf-8'?>
				<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
					<s:Body>
						<u:$action xmlns:u='$uri'>
							<NewIndex>$option2</NewIndex>
							<NewEnable>1</NewEnable>
						</u:$action>
					</s:Body>
				</s:Envelope>" | grep "<New" | awk -F"</" '{print $1}' |sed -En "s/<(.*)>(.*)/\1 \2/p"
			echo "Answering machine is switched ON"

		# Switch OFF the TAM
	elif [ "$option3" = "OFF" ]; then
			action='SetEnable'

			if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi

			curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" \
			-H 'Content-Type: text/xml; charset="utf-8"' \
			-H "SoapAction:$uri#$action" \
			-d "<?xml version='1.0' encoding='utf-8'?>
					<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
						<s:Body>
							<u:$action xmlns:u='$uri'>
								<NewIndex>$option2</NewIndex>
								<NewEnable>0</NewEnable>
							</u:$action>
						</s:Body>
					</s:Envelope>" | grep "<New" | awk -F"</" '{print $1}' |sed -En "s/<(.*)>(.*)/\1 \2/p"
			echo "Answering machine is switched OFF"

		# Get CallList from TAM
	elif [ "$option3" = "GetMsgs" ]; then
			action='GetMessageList'

			if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi

			curlOutput1=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" \
			-H 'Content-Type: text/xml; charset="utf-8"' \
			-H "SoapAction:$uri#$action" \
			-d "<?xml version='1.0' encoding='utf-8'?>
				<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
					<s:Body>
						<u:$action xmlns:u='$uri'>
							<NewIndex>$option2</NewIndex>
						</u:$action>
					</s:Body>
				</s:Envelope>" | grep "<New" | awk -F"</" '{print $1}' |sed -En "s/<(.*)>(.*)/\1 \2/p")

			#WGETresult=$(wget -O - "$curlOutput1" 2>/dev/null) Doesn't work with double quotes. Therefore in line below the shellcheck fails.
			WGETresult=$(wget -O - "$curlOutput1" 2>/dev/null)
			echo "$WGETresult"

		fi
}

### ----------------------------------------------------------------------------------------------------- ###
### -------------------------------- FUNCTION OnTel - TR-064 Protocol ----------------------------------- ###
### ---------------------- Function to get the call list for a given number of days --------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

OnTel() {
		location="/upnp/control/x_contact"
		uri="urn:dslforum-org:service:X_AVM-DE_OnTel:1"

		if [ "$option2" = "GetCallList" ]; then
			action='GetCallList'

			if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi

			listurl=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" \
			-H 'Content-Type: text/xml; charset="utf-8"' \
			-H "SoapAction:$uri#$action" \
			-d "<?xml version='1.0' encoding='utf-8'?>
				<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
					<s:Body>
						<u:$action xmlns:u='$uri'>
						</u:$action>
					</s:Body>
				</s:Envelope>" | grep "<New" | awk -F"</" '{print $1}' | sed -En "s/<(.*)>(.*)/\1 \2/p" | awk '{print $2}')

			curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "$listurl&days=$option3"
		fi

}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------ FUNCTION WLANstate - TR-064 Protocol --------------------------------- ###
### ----- Function to switch ON or OFF 2.4 and/or 5 Ghz WiFi and also getting the state of the WiFi ----- ###
### ----------------------------------------------------------------------------------------------------- ###

WLANstate() {

	# Building the inputs for the SOAP Action based on which WiFi to switch ON/OFF

	if [ "$option1" = "WLAN_2G" ] || [ "$option1" = "WLAN" ]; then
		location="/upnp/control/wlanconfig1"
		uri="urn:dslforum-org:service:WLANConfiguration:1"
		action='SetEnable'
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		if [ "$option2" = "0" ] || [ "$option2" = "1" ]; then echo "Sending WLAN_2G $1"; curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'><NewEnable>$option2</NewEnable></u:$action></s:Body></s:Envelope>" -s > /dev/null; fi # Changing the state of the WIFI

		action='GetInfo'
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		if [ "$option2" = "STATE" ]; then
			curlOutput1=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewEnable | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			curlOutput2=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSSID | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			echo "2,4 Ghz Network $curlOutput2 is $curlOutput1"
		fi

		action='SetChannel'
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi
		
		if [ "$option2" = "CHANGECH" ]; then
			channels=("1" "2" "3" "4" "5" "6" "7" "8" "9" "10" "11" "12" "13")
			case " ${channels[*]} " in
				*" $option3 "*) 
					NEW_CH="$option3"
    				;;
				*)
					NEW_CH=$( shuf -e ${channels[@]} -n1 )
    				;;
			esac
			echo "2.4Ghz: Change channel"; curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'><NewChannel>$NEW_CH</NewChannel></u:$action></s:Body></s:Envelope>" -s > /dev/null;
			echo "2.4Ghz: Channel changed to $NEW_CH"
		fi


		action='GetSSID'
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		if [ "$option2" =  "QRCODE" ]; then
			ssid=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSSID | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			action='GetSecurityKeys'
			keyPassphrase=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewKeyPassphrase | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			echo "QR Code for 2,4 Ghz:"
			qrencode -t ansiutf8 "WIFI:S:$ssid;T:WPA;P:$keyPassphrase;;"
			echo ""
		fi
	fi

	if [ "$option1" = "WLAN_5G" ] || [ "$option1" = "WLAN" ] || [ "$option1" = "WLAN_5G_CH2" ]; then
		location="/upnp/control/wlanconfig2"
		uri="urn:dslforum-org:service:WLANConfiguration:2"
		action='SetEnable'

		if [ "$option1" = "WLAN_5G_CH2" ]; then
			location="/upnp/control/wlanconfig3"
			uri="urn:dslforum-org:service:WLANConfiguration:3"
			action='SetEnable'
		fi
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		if [ "$option2" = "0" ] || [ "$option2" = "1" ]; then echo "Sending WLAN_5G $1"; curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'><NewEnable>$option2</NewEnable></u:$action></s:Body></s:Envelope>" -s > /dev/null; fi # Changing the state of the WIFI

		action='GetInfo'
		if [ "$option2" = "STATE" ]; then
			curlOutput1=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewEnable | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			curlOutput2=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSSID | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			echo "  5 Ghz Network $curlOutput2 is $curlOutput1"
		fi

		action='SetChannel'
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		if [ "$option2" = "CHANGECH" ]; then
			channels=("36" "40" "44" "48" "52" "56" "60" "64" "100" "104" "108" "112" "116" "120" "124" "128") 
			case " ${channels[*]} " in
				*" $option3 "*) 
					NEW_CH="$option3"
    				;;
				*)
					NEW_CH=$( shuf -e ${channels[@]} -n1 )
    				;;
			esac
			echo "5Ghz: Changing channel"; curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'><NewChannel>$NEW_CH</NewChannel></u:$action></s:Body></s:Envelope>" -s > /dev/null;
			echo "5Ghz: Channel changed to $NEW_CH"
		fi

		action='GetSSID'
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		if [ "$option2" =  "QRCODE" ]; then
			ssid=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSSID | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			action='GetSecurityKeys'
			keyPassphrase=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewKeyPassphrase | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
			echo "QR Code for 5 Ghz:"
			qrencode -t ansiutf8 "WIFI:S:$ssid;T:WPA;P:$keyPassphrase;;"
			echo ""
		fi
	fi

	if [ "$option1" = "WLAN_GUEST" ] || [ "$option1" = "WLAN" ]; then
		wlanNum=$(getWLANGUESTNum)
		if [ -z "$wlanNum" ]; then
			echo "Guest Network not available"
		else
			location="/upnp/control/wlanconfig$wlanNum"
			uri="urn:dslforum-org:service:WLANConfiguration:$wlanNum"
			action='SetEnable'
		
			if verify_action_availability "$location" "$uri" "$action"; then
					# Do nothing but continue script execution
					:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi

			if [ "$option2" = "0" ] || [ "$option2" = "1" ]; then echo "Sending WLAN_GUEST $1"; curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'><NewEnable>$option2</NewEnable></u:$action></s:Body></s:Envelope>" -s > /dev/null; fi

			action='GetInfo'
		
			if verify_action_availability "$location" "$uri" "$action"; then
					# Do nothing but continue script execution
					:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi

			if [ "$option2" = "STATE" ]; then
				curlOutput1=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewEnable | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
				curlOutput2=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSSID | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
				echo "  Guest Network $curlOutput2 is $curlOutput1"
			fi

			action='GetSSID'
		
			if verify_action_availability "$location" "$uri" "$action"; then
					# Do nothing but continue script execution
					:
			else
				echo "Action '$action' canot be executed, because it seems to be not available."
				echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
				return
			fi

			if [ "$option2" =  "QRCODE" ]; then
				ssid=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSSID | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
				action='GetSecurityKeys'
				keyPassphrase=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewKeyPassphrase | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
				echo "QR Code for Guest Wifi:"
				qrencode -t ansiutf8 "WIFI:S:$ssid;T:WPA;P:$keyPassphrase;;"
				echo ""
			fi
		fi
	fi
}

### ----------------------------------------------------------------------------------------------------- ###
### --------------------------- FUNCTION RepeaterWLANstate - TR-064 Protocol ---------------------------- ###
### -------------------------- Function to switch OFF the WiFi of the repeater -------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

RepeaterWLANstate() {

	# Building the inputs for the SOAP Action

	location="/upnp/control/wlanconfig1"
	uri="urn:dslforum-org:service:WLANConfiguration:1"
	action='SetEnable'
		
	if verify_action_availability "$location" "$uri" "$action"; then
			# Do nothing but continue script execution
			:
	else
		echo "Action '$action' canot be executed, because it seems to be not available."
		echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
		return
	fi

	echo "Sending Repeater WLAN $1"; curl -k -m 5 --anyauth -u "$RepeaterUSER:$RepeaterPW" "http://$RepeaterIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'><NewEnable>$option2</NewEnable></u:$action></s:Body></s:Envelope>" -s > /dev/null

}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------- FUNCTION WakeOnLAN - TR-064 Protocol -------------------------------- ###
### ------------------------------- Function to switch on devices via LAN ------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

WakeOnLAN() {


	# Building the inputs for the SOAP Action
	DEVICE_MAC=$option2

	# TR-064 service information
	SERVICE="urn:dslforum-org:service:Hosts:1"
	CONTROL_URL="/upnp/control/hosts"
	ACTION='X_AVM-DE_WakeOnLANByMACAddress'

	if verify_action_availability "$CONTROL_URL" "$SERVICE" "$ACTION"; then
			# Do nothing but continue script execution
			:
	else
		echo "Action '$action' canot be executed, because it seems to be not available."
		echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
		return
	fi

	# Send the SOAP request
	RESPONSE=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$CONTROL_URL" \
		-H 'Content-Type: text/xml; charset="utf-8"' \
		-H "SoapAction: $SERVICE#$ACTION" \
		-d "<?xml version='1.0' encoding='utf-8'?>
		<s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
		<s:Body>
			<u:$ACTION xmlns:u='$SERVICE'>
				<NewMACAddress>${DEVICE_MAC}</NewMACAddress>
			</u:$ACTION>
		</s:Body>
		</s:Envelope>")

	# Check the response and print the result
	if echo "$RESPONSE" | grep -q '<u:X_AVM-DE_WakeOnLANByMACAddressResponse xmlns:u="urn:dslforum-org:service:Hosts:1"></u:X_AVM-DE_WakeOnLANByMACAddressResponse>'; then
		echo "Wake-on-LAN request was successful sent to MAC-Address: $option2."
	else
		echo "Wake-on-LAN request failed or no response received (used MAC-Address: $option2)."
	fi


}

### ----------------------------------------------------------------------------------------------------- ###
### --------------------------------- FUNCTION Reboot - TR-064 Protocol --------------------------------- ###
### ------------------------ Function to reboot the Fritz!Box or Fritz!Repeater ------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

Reboot() {

	# Building the inputs for the SOAP Action

	location="/upnp/control/deviceconfig"
	uri="urn:dslforum-org:service:DeviceConfig:1"
	action='Reboot'
		
	if verify_action_availability "$location" "$uri" "$action"; then
			# Do nothing but continue script execution
			:
	else
		echo "Action '$action' canot be executed, because it seems to be not available."
		echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
		return
	fi

	if [[ "$option2" = "Box" ]]; then echo "Sending Reboot command to $1"; curl -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" -s > /dev/null; fi
	if [[ "$option2" = "Repeater" ]]; then echo "Sending Reboot command to $1"; curl -k -m 5 --anyauth -u "$RepeaterUSER:$RepeaterPW" "http://$RepeaterIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" -s > /dev/null; fi
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------- FUNCTION FritzBox Conf Backup - TR-064 Protocol --------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

# Encrypted TR-064 request, necessary for the token of the second factor authentication and the backup password
# Parameters: location, service, action, XML of the action arguments (optional), token (optional)
secureRequest() {
	local header=""
	[ -n "$5" ] && header="<s:Header><avm:token xmlns:avm='avm.de' s:mustUnderstand='1'>$5</avm:token></s:Header>"

	curl -s -k -m 60 --anyauth -u "$BoxUSER:$BoxPW" "https://$BoxIP:$securityPort$1" \
		-H 'Content-Type: text/xml; charset="utf-8"' \
		-H "SoapAction:$2#$3" \
		-d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>$header<s:Body><u:$3 xmlns:u='$2'>$4</u:$3></s:Body></s:Envelope>"
}

# Prints the content of an XML element. Parameter: name of the element
xmlElement() {
	tr -d '\r\n' | sed -n "s/.*<$1>\([^<]*\)<.*/\1/p"
}

# Second factor authentication (X_AVM-DE_Auth): The user has to press a button on the Fritz!Box or to dial a code
# The token for the following requests is stored in authToken
confirmSecondFactor() {
	local location="/upnp/control/x_auth" service="urn:dslforum-org:service:X_AVM-DE_Auth:1"
	local response state methods code attempt curlStatus waited=0

	for attempt in 1 2 3; do
		response=$(secureRequest "$location" "$service" "SetConfig" "<NewAction>start</NewAction>")
		curlStatus=$?
		state=$(xmlElement "NewState" <<< "$response")
		authToken=$(xmlElement "NewToken" <<< "$response")
		[ -n "$state" ] && { [ "$state" != "waitingforauth" ] || [ -n "$authToken" ]; } && break
		# No usable answer, e.g. because a previous confirmation is still active: end it and try again
		if [ "$attempt" -lt 3 ]; then
			secureRequest "$location" "$service" "SetConfig" "<NewAction>stop</NewAction>" "$authToken" > /dev/null
			sleep 3
		fi
	done
	if [ -z "$state" ] || { [ "$state" = "waitingforauth" ] && [ -z "$authToken" ]; }; then
		echo "Error: The confirmation could not be started (state: ${state:-none}, error: $(xmlElement "errorCode" <<< "$response") $(xmlElement "errorDescription" <<< "$response"), curl: $curlStatus). Please try again in 2 minutes." >&2
		return 1
	fi
	methods=$(xmlElement "NewMethods" <<< "$response")

	if [ "$state" = "waitingforauth" ] && [ -n "$authToken" ]; then
		echo "The Fritz!Box requires a confirmation for the backup. Please do one of the following within 2 minutes:"
		[[ "$methods" == *button* ]] && echo "  - Press any button on the Fritz!Box"
		code=$(sed -n 's/.*dtmf;\([^,;]*\).*/\1/p' <<< "$methods")
		[ -n "$code" ] && echo "  - Dial $code on a phone connected to the Fritz!Box"

		while [ "$state" = "waitingforauth" ] && [ "$waited" -lt 120 ]; do
			sleep 2
			waited=$((waited + 2))
			state=$(secureRequest "$location" "$service" "GetState" "" "$authToken" | xmlElement "NewState")
		done
	fi

	case "$state" in
		authenticated) echo "Confirmed."; return 0 ;;
		blocked) echo "Error: Too many attempts. The Fritz!Box blocks the confirmation for up to 60 minutes." >&2 ;;
		anotherauthprocess) echo "Error: Another confirmation is already running. Please try again in 2 minutes." >&2 ;;
		waitingforauth|stopped) echo "Error: The backup was not confirmed in time." >&2 ;;
		*) echo "Error: The confirmation failed (state: ${state:-unknown})." >&2 ;;
	esac
	[ "$state" = "waitingforauth" ] && secureRequest "$location" "$service" "SetConfig" "<NewAction>stop</NewAction>" "$authToken" > /dev/null
	return 1
}

confBackup() {
		local securityPort authToken="" password arguments response errorCode downloadUrl file

		# Check if credentials are configured
		if [ "$BoxUSER" = "YourUser" ]; then
			echo "Error: Please save your Fritz!Box credentials first: ./fritzBoxShell.sh SETCREDENTIALS"
			return 1
		fi
		
		location="/upnp/control/deviceinfo"
		uri="urn:dslforum-org:service:DeviceInfo:1"
		action='GetSecurityPort'
		
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		securityPort=$(curl -s -k -m 5 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction:$uri#$action" -d "<?xml version='1.0' encoding='utf-8'?><s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'><s:Body><u:$action xmlns:u='$uri'></u:$action></s:Body></s:Envelope>" | grep NewSecurityPort | awk -F">" '{print $2}' | awk -F"<" '{print $1}')
		
		#echo "$securityPort"

		location="/upnp/control/deviceconfig"
		uri="urn:dslforum-org:service:DeviceConfig:1"
		action='X_AVM-DE_GetConfigFile'
		# option2='testing'  # REMOVED: Fixed hardcoded password that overrides user input (Issue #60)
			
		if verify_action_availability "$location" "$uri" "$action"; then
				# Do nothing but continue script execution
				:
		else
			echo "Action '$action' canot be executed, because it seems to be not available."
			echo "You can try with "fritzBoxShell.sh ACTIONS" to get a list of available services and actions."
			return
		fi

		password=$(sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' <<< "$option2")
		arguments="<NewX_AVM-DE_Password>$password</NewX_AVM-DE_Password>"

		# Get the config file URL from Fritz!Box
		response=$(secureRequest "$location" "$uri" "$action" "$arguments")
		errorCode=$(xmlElement "errorCode" <<< "$response")
		if [ "$errorCode" = "866" ]; then # Second factor authentication required
			confirmSecondFactor || return 1
			response=$(secureRequest "$location" "$uri" "$action" "$arguments" "$authToken")
			errorCode=$(xmlElement "errorCode" <<< "$response")
		fi

		downloadUrl=$(xmlElement "NewX_AVM-DE_ConfigFileUrl" <<< "$response" | sed 's/&amp;/\&/g')
		if [ -z "$downloadUrl" ]; then
			case "$errorCode" in
				867) echo "Error: Too many attempts. The Fritz!Box blocks the confirmation for up to 60 minutes." >&2 ;;
				868) echo "Error: Another confirmation is already running. Please try again in 2 minutes." >&2 ;;
				*) echo "Error: The Fritz!Box did not create a backup (error ${errorCode:-unknown}: $(xmlElement "errorDescription" <<< "$response"))." >&2 ;;
			esac
			return 1
		fi

		# File Download
		file="$backupConfFolder$(date '+%Y%m%d_%H%M%S')_$backupConfFilename.export"
		if ! curl -s -k -f -m 120 "$downloadUrl" -o "$file" --anyauth -u "$BoxUSER:$BoxPW" || ! head -n 1 "$file" | grep -a -q "CONFIGURATION EXPORT"; then
			rm -f "$file"
			echo "Error: The backup file could not be downloaded to $file." >&2
			return 1
		fi
		echo "File successfully downloaded: $file"
}

### ----------------------------------------------------------------------------------------------------- ###
### --------------------------- FUNCTION FritzBox Send SMS - TR-064 Protocol ---------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

sendSMS() {
    # Try multiple service endpoints for SMS functionality
    # Method 1: TAM service (original implementation)
    location1="/upnp/control/x_tam"
    uri1="urn:dslforum-org:service:X_AVM-DE_TAM:1"
    
    # Method 2: Messaging service (alternative)
    location2="/upnp/control/messaging"
    uri2="urn:dslforum-org:service:X_AVM-DE_Messaging:1"
    
    # Method 3: OnTel service (another alternative)
    location3="/upnp/control/x_contact"
    uri3="urn:dslforum-org:service:X_AVM-DE_OnTel:1"

    action='X_AVM-DE_SendSMS'
    PHONE_NUMBER=$option2
    MESSAGE=$option3

    # Input validation
    if [ -z "$PHONE_NUMBER" ] || [ -z "$MESSAGE" ]; then
        echo "Error: Both phone number and message are required."
        echo "Usage: ./fritzBoxShell.sh SENDSMS <phone_number> <message>"
        return 1
    fi

    echo "=== SMS SEND DEBUG INFORMATION ==="
    echo "Phone Number: $PHONE_NUMBER"
    echo "Message: $MESSAGE"
    echo "Attempting to find SMS service..."
    echo ""

    # Determine which service to use
    location=""
    uri=""
    service_method=""

    # Test Method 1 first (TAM service - original)
    echo "Testing Method 1: TAM service..."
    if verify_action_availability "$location1" "$uri1" "$action" 2>/dev/null; then
        location="$location1"
        uri="$uri1"
        service_method="TAM service"
        echo "✓ Found SMS capability in TAM service"
    # Test Method 2 (Messaging service)
    elif verify_action_availability "$location2" "$uri2" "$action" 2>/dev/null; then
        location="$location2"
        uri="$uri2"
        service_method="Messaging service"
        echo "✓ Found SMS capability in Messaging service"
    # Test Method 3 (OnTel service)
    elif verify_action_availability "$location3" "$uri3" "$action" 2>/dev/null; then
        location="$location3"
        uri="$uri3"
        service_method="OnTel service"
        echo "✓ Found SMS capability in OnTel service"
    else
        echo "❌ SMS functionality not found in any known service."
        echo ""
        echo "=== DEBUGGING HELP ==="
        echo "To find SMS services on your Fritz!Box, try:"
        echo "1. ./fritzBoxShell.sh ACTIONS"
        echo "2. Look for services containing 'SMS', 'Message', or 'OnTel'"
        echo "3. Check if any service has 'X_AVM-DE_SendSMS' action"
        echo ""
        echo "Known possible service locations to check manually:"
        echo "- /upnp/control/x_tam (TAM service)"
        echo "- /upnp/control/messaging (Messaging service)"
        echo "- /upnp/control/x_contact (OnTel service)"
        echo "- /upnp/control/x_voip (VoIP service)"
        return 1
    fi

    echo "Using: $service_method"
    echo "Service URI: $uri"
    echo "Control URL: $location"
    echo ""

    # Perform the SMS send
    echo "Sending SMS..."
    RESPONSE=$(curl -s -k -m 30 --anyauth -u "$BoxUSER:$BoxPW" "http://$BoxIP:49000$location" \
        -H 'Content-Type: text/xml; charset="utf-8"' \
        -H "SoapAction:$uri#$action" \
        -d "<?xml version='1.0' encoding='utf-8'?>
            <s:Envelope s:encodingStyle='http://schemas.xmlsoap.org/soap/encoding/' xmlns:s='http://schemas.xmlsoap.org/soap/envelope/'>
                <s:Body>
                    <u:$action xmlns:u='$uri'>
                        <NewPhoneNumber>$PHONE_NUMBER</NewPhoneNumber>
                        <NewMessage>$MESSAGE</NewMessage>
                    </u:$action>
                </s:Body>
            </s:Envelope>")
    
    echo "=== RESPONSE FROM FRITZ!BOX ==="
    if [ -n "$RESPONSE" ]; then
        echo "$RESPONSE"
        
        # Check for common success/error indicators
        if echo "$RESPONSE" | grep -q "soap:Fault\|faultstring"; then
            echo ""
            echo "❌ SOAP Fault detected - SMS sending likely failed"
            echo "Check the fault details above for more information"
            return 1
        elif echo "$RESPONSE" | grep -q "SendSMSResponse\|NewResult"; then
            echo ""
            echo "✓ SMS appears to have been sent successfully"
            return 0
        else
            echo ""
            echo "⚠️  Unclear response - SMS status unknown"
            echo "Please check your Fritz!Box SMS outbox to verify"
            return 0
        fi
    else
        echo "❌ No response received from Fritz!Box"
        echo "This could indicate a network issue or unsupported functionality"
        return 1
    fi
}

### ----------------------------------------------------------------------------------------------------- ###
### ------------------------------------- FUNCTION script_version --------------------------------------- ###
### ----------------------------------------------------------------------------------------------------- ###

script_version(){
		echo "fritzBoxShell.sh version ${version}"
}

DisplayArguments() {
	echo ""
	echo "Invalid Action and/or parameter. Possible combinations:"
	echo ""
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "|  Action         | Parameter                 | Description                                                                 |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "| DEVICEINFO      | STATE                     | Show information about your Fritz!Box like ModelName, SN, etc.              |"
	echo "| WLAN_2G         | 0 or 1 or STATE           | Switching ON, OFF or checking the state of the 2,4 Ghz WiFi                 |"
	echo "| WLAN_2G         | STATISTICS                | Statistics for the 2,4 Ghz WiFi easily digestible by telegraf               |"
	echo "| WLAN_2G         | QRCODE                    | Show a qr code to connect to the 2,4 Ghz WiFi                               |"
	echo "| WLAN_2G         | CHANGECH and <channel>    | Change channel of the 2,4 Ghz WiFi to optional <channel> (random if absent) |"
	echo "| WLAN_5G         | 0 or 1 or STATE           | Switching ON, OFF or checking the state of the 5 Ghz WiFi                   |"
	echo "| WLAN_5G         | STATISTICS                | Statistics for the 5 Ghz WiFi easily digestible by telegraf                 |"
	echo "| WLAN_5G         | QRCODE                    | Show a qr code to connect to the 5 Ghz WiFi                                 |"
	echo "| WLAN_5G         | CHANGECH and <channel>    | Change channel of the 5 Ghz WiFi to optional <channel> (random if absent)   |"
	echo "| WLAN_5G_CH2     | STATISTICS                | Statistics for the 2nd Ch of the 5 Ghz WiFi easily digestible by telegraf   |"
	echo "| WLAN_GUEST      | 0 or 1 or STATE           | Switching ON, OFF or checking the state of the Guest WiFi                   |"
	echo "| WLAN_GUEST      | STATISTICS                | Statistics for the Guest WiFi easily digestible by telegraf                 |"
	echo "| WLAN_GUEST      | QRCODE                    | Show a qr code to connect to the Guest WiFi                                 |"
	echo "| WLAN            | 0 or 1 or STATE           | Switching ON, OFF or checking the state of the 2,4Ghz and 5 Ghz WiFi        |"
	echo "| WLAN            | QRCODE                    | Show a qr code to connect to the 2,4 and 5 Ghz WiFi                         |"
	echo "| WLAN            | CHANGECH and <channel>    | Change channel of the 2,4 and 5 Ghz WiFi to optional <channel>              |"
	echo "| WLAN            | CLIENTS                   | Connected WiFi clients with signal strength, speed and channel width        |"
	echo "|                 |                           | (also for WLAN_2G, WLAN_5G, WLAN_5G_CH2 and WLAN_GUEST)                     |"
	echo "| COUNT           | <option> optional -withIP | Counts devices for <option> (2.4 , 5, ETH, all) + lists optionally the IPs  |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "| TAM             | <index> and GetInfo       | e.g. TAM 0 GetInfo (gives info about answering machine)                     |"
	echo "| TAM             | <index> and ON or OFF     | e.g. TAM 0 ON (switches ON the answering machine)                           |"
	echo "| TAM             | <index> and GetMsgs       | e.g. TAM 0 GetMsgs (gives XML formatted list of messages)                   |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "| OnTel           | GetCallList and <days>    | e.g. OnTel GetCallList 7 for all calls of the last seven days               |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "| LED             | 0 or 1                    | Switching ON (1) or OFF (0) the LEDs in front of the Fritz!Box              |"
	echo "| LED_BRIGHTNESS  | 1 or 2 or 3               | Setting the brightness of the LEDs in front of the Fritz!Box                |"
	echo "| KEYLOCK         | 0 or 1                    | Activate (1) or deactivate (0) the Keylock (buttons de- or activated)       |"
	echo "| SIGNAL_STRENGTH | 100,50,25,12 or 6 %       | Set your signal strength (channel settings will then be set to manual)      |"
	echo "| WIREGUARD_VPN   | <name> and 0 or 1         | Name of your connection in \"\" (e.g. \"Test 1\"). 0 (OFF) and 1 (ON)           |"
	echo "| IPSEC_VPN       | <name> and 0 or 1         | Name of your connection in \"\" (e.g. \"Test 1\"). 0 (OFF) and 1 (ON)           |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "| MISC_LUA        | totalConnectionsWLAN      | Number of total connected WLAN clients (incl. full Mesh)                    |"
	echo "| MISC_LUA        | totalConnectionsWLAN2G    | Number of total connected 2,4 Ghz WLAN clients (incl. full Mesh)            |"
	echo "| MISC_LUA        | totalConnectionsWLAN5G    | Number of total connected 5 Ghz WLAN clients (incl. full Mesh)              |"
	echo "| MISC_LUA        | totalConnectionsWLANguest | Number of total connected Guest WLAN clients (incl. full Mesh)              |"
	echo "| MISC_LUA        | totalConnectionsLAN       | Number of total connected LAN clients (incl. full Mesh)                     |"
	echo "| MISC_LUA        | ReadLog                   | Readout of the event log on the console                                     |"
	echo "| MISC_LUA        | ResetLog                  | Reset the event log                                                         |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
    echo "| LAN             | STATE                     | Statistics for the LAN easily digestible by telegraf                        |"
    echo "| LAN             | COUNT                     | Total number of connected devices through ethernet                          |"
	echo "| DSL             | STATE                     | Statistics for the DSL easily digestible by telegraf                        |"
	echo "| WAN             | STATE                     | Statistics for the WAN easily digestible by telegraf                        |"
	echo "| WAN             | RECONNECT                 | Ask for a new IP Address from your provider                                 |"
	echo "| LINK            | STATE                     | Statistics for the WAN DSL LINK easily digestible by telegraf               |"
	echo "| IGDWAN          | STATE                     | Statistics for the WAN LINK easily digestible by telegraf                   |"
	echo "| IGDDSL          | STATE                     | Statistics for the DSL LINK easily digestible by telegraf                   |"
	echo "| IGDIP           | STATE                     | Statistics for the DSL IP easily digestible by telegraf                     |"
	echo "| REPEATER        | 0                         | Switching OFF the WiFi of the Repeater                                      |"
	echo "| REBOOT          | Box or Repeater           | Rebooting your Fritz!Box or Fritz!Repeater                                  |"
	echo "| UPNPMetaData    | STATE or <filename>       | Full unformatted output of tr64desc.xml to console or file                  |"
	echo "| IGDMetaData     | STATE or <filename>       | Full unformatted output of igddesc.xml to console or file                   |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "| BACKUP          | <password>                | Parameter <password> to define a password for your conf file                |"
	echo "| SENDSMS         | <NUMBER> and <MESSAGE>    | ALPHA - NOT TESTED YET                                                      |"
	echo "| KIDS            | userid and true|false     | Block / unblock internet access for certain machine                         |"
	echo "| SETPROFILE      | <device> and <profile>    | Put a device (name, MAC, IP or LAN-Dev-ID) into a profile (name or ID)      |"
	echo "| WOL             | <MAC-ADDRESS>             | Send a Wake-On-LAN request to a ethernet device                             |"
	echo "| LISTDEVICES     |                           | List all known devices with name, MAC, IP, device ID and profile info       |"
	echo "| LISTPROFILES    |                           | List available filter profiles for use with SETPROFILE                      |"
	echo "| DEVICEPROFILES  |                           | Show devices with their current profile assignments                         |"
	echo "| DEVICEBLOCK     | device name or IP address | Block internet access for a device using TR-064 HostFilter service          |"
	echo "| DEVICEUNBLOCK   | device name or IP address | Unblock internet access for a device using TR-064 HostFilter service        |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo "| SETCREDENTIALS  | Box or Repeater, (FILE)   | Save username and password in the system keychain (or in a file with FILE)  |"
	echo "| DELETECREDENTIALS | Box or Repeater         | Delete the saved username and password                                      |"
	echo "| VERSION         |                           | Version of the fritzBoxShell.sh                                             |"
	echo "| ACTIONS         |                           | Loop through all services and actions and make SOAP CALL                    |"
	echo "|-----------------|---------------------------|-----------------------------------------------------------------------------|"
	echo ""
	cat <<END
Supported command line options and their related environment value:
  --boxip <IP address>      <-> BoxIP="<IP address>"
  --boxuser <user>          <-> BoxUSER="<user>"
  --boxpw <password>        <-> BoxPW="<password>"
  --repeaterip <IP address> <-> RepeaterIP="<IP address>"
  --repeateruser <user>     <-> RepeaterUSER="<user>"
  --repeaterpw <password>   <-> RepeaterPW="<password>"

Supported optional output format/filter:
  -O|--outputformat influx|graphite|mrtg
  -F|--outputfilter <regular expression>

Only for LISTDEVICES, DEVICEPROFILES and LISTPROFILES:
  -O|--outputformat csv|json
  -S|--sort <column>
     LISTDEVICES:    $(listColumns LISTDEVICES)
     DEVICEPROFILES: $(listColumns DEVICEPROFILES)
     LISTPROFILES:   $(listColumns LISTPROFILES)
END

  exit 1
}

# Check if an argument was supplied for shell script
if [ $# -eq 0 ]
then
  DisplayArguments
elif [ -z "$2" ]
then
        if [ "$option1" = "VERSION" ]; then
                script_version
		elif [ "$option1" = "ACTIONS" ]; then
			TR064_actions
		elif [ "$option1" = "LISTDEVICES" ]; then
			ListAllDevices
		elif [ "$option1" = "LISTPROFILES" ]; then
			ListProfiles
		elif [ "$option1" = "DEVICEPROFILES" ]; then
			ListDevicesWithProfiles
		elif [ "$option1" = "SETCREDENTIALS" ]; then
			setCredentials
		elif [ "$option1" = "DELETECREDENTIALS" ]; then
			deleteCredentials
        else DisplayArguments
        fi
else
	#If argument was provided, check which function to be called
	if [ "$option1" = "WLAN_2G" ] || [ "$option1" = "WLAN_5G" ] || [ "$option1" = "WLAN_5G_CH2" ] || [ "$option1" = "WLAN_GUEST" ] || [ "$option1" = "WLAN" ]; then
		if [ "$option2" = "1" ]; then WLANstate "ON";
		elif [ "$option2" = "0" ]; then WLANstate "OFF";
		elif [ "$option2" = "STATE" ]; then WLANstate "STATE";
		elif [ "$option2" = "CHANGECH" ]; then WLANstate "CHANGECH";
		elif [ "$option2" = "QRCODE" ]; then
			if ! command -v qrencode &> /dev/null; then
				echo "Error: qrencode is request to show the qr code. Not installed on this machine"
				exit 1
			fi
			WLANstate "QRCODE";
		elif [ "$option2" = "STATISTICS" ]; then
			if [ "$option1" = "WLAN_2G" ]; then WLANstatistics;
			elif [ "$option1" = "WLAN_5G" ]; then WLAN5statistics;
			elif [ "$option1" = "WLAN_5G_CH2" ]; then WLAN5statistics_ch2;
			elif [ "$option1" = "WLAN_GUEST" ]; then WLANGUESTstatistics;
			else DisplayArguments
			fi
		elif [ "$option2" = "CLIENTS" ]; then WLANclients "$option1";
		else DisplayArguments
		fi
	elif [ "$option1" = "LAN" ]; then
		if [ "$option2" = "STATE" ]; then LANstate "$option2";
		elif [ "$option2" = "COUNT" ]; then LANcount "$option2";
		else DisplayArguments
		fi
	elif [ "$option1" = "DSL" ]; then
		if [ "$option2" = "STATE" ]; then DSLstate "$option2";
		else DisplayArguments
		fi
	elif [ "$option1" = "WAN" ]; then
		if [ "$option2" = "STATE" ]; then WANstate "$option2";
  elif [ "$option2" = "RECONNECT" ]; then WANreconnect "$option2";
		else DisplayArguments
		fi
	elif [ "$option1" = "LINK" ]; then
		if [ "$option2" = "STATE" ]; then WANDSLLINKstate "$option2";
		else DisplayArguments
		fi
	elif [ "$option1" = "IGDWAN" ]; then
		if [ "$option2" = "STATE" ]; then IGDWANstate "$option2";
		else DisplayArguments
		fi
	elif [ "$option1" = "IGDDSL" ]; then
		if [ "$option2" = "STATE" ]; then IGDDSLLINKstate "$option2";
		else DisplayArguments
		fi
	elif [ "$option1" = "IGDIP" ]; then
		if [ "$option2" = "STATE" ]; then IGDIPstate "$option2";
		else DisplayArguments
		fi
	elif [ "$option1" = "UPNPMetaData" ]; then
		UPNPMetaData "$option2";
	elif [ "$option1" = "IGDMetaData" ]; then
		IGDMetaData "$option2";
	elif [ "$option1" = "DEVICEINFO" ]; then
		Deviceinfo "$option2";
	elif [ "$option1" = "LED" ]; then
		LEDswitch "$option2";
	elif [ "$option1" = "LED_BRIGHTNESS" ]; then
		LEDbrightness "$option2";
	elif [ "$option1" = "KEYLOCK" ]; then
		keyLockSwitch "$option2";
	elif [ "$option1" = "SIGNAL_STRENGTH" ]; then
		SignalStrengthChange "$option2";
	elif [ "$option1" = "WIREGUARD_VPN" ]; then
		if [ "$option2" = "" ]; then echo "Please enter VPN Wireguard connection"
		else WireguardVPNstate "$option2" "$option3";
		fi
	elif [ "$option1" = "IPSEC_VPN" ]; then
		if [ "$option2" = "" ]; then echo "Please enter VPN IPSec connection"
		else IpSecVPNstate "$option2" "$option3";
		fi
	elif [ "$option1" = "MISC_LUA" ]; then
		if [ "$option2" = "ReadLog" ]; then ReadEventLog
		elif [ "$option2" = "ResetLog" ]; then LUAmisc_Log
		else LUAmisc "$option2";
		fi
	elif [ "$option1" = "TAM" ]; then
		if [[ $option2 =~ ^[+-]?[0-9]+$ ]] && { [ "$option3" = "GetInfo" ] || [ "$option3" = "ON" ] || [ "$option3" = "OFF" ] || [ "$option3" = "GetMsgs" ];}; then TAM
		else DisplayArguments
		fi
	elif [ "$option1" = "OnTel" ]; then
		if [ "$option2" = "GetCallList" ]; then OnTel
		else DisplayArguments
		fi
	elif [ "$option1" = "REPEATER" ]; then
		if [ "$option2" = "1" ]; then RepeaterWLANstate "ON"; # Usually this will not work because there is no connection possible to the Fritz!Repeater as long as WiFi is OFF
		elif [ "$option2" = "0" ]; then RepeaterWLANstate "OFF";
		else DisplayArguments
		fi
	elif [ "$option1" = "REBOOT" ]; then
		Reboot "$option2"
    elif [ "$option1" = "KIDS" ]; then
        SetInternet "$option2" "$option3";
    elif [ "$option1" = "SETPROFILE" ]; then
    	SetProfile "$option2" "$option3" "$option4";
	elif [ "$option1" = "BACKUP" ]; then
        confBackup "$option2";
	elif [ "$option1" = "SENDSMS" ]; then
        sendSMS "$option2" "$option3";
	elif [ "$option1" = "WOL" ]; then
        WakeOnLAN "$option2";
	elif [ "$option1" = "COUNT" ]; then
		get_filtered_clients "$option2" "$option3";
	elif [ "$option1" = "DEVICEBLOCK" ]; then
		controlDeviceInternet "$option2" "BLOCK";
	elif [ "$option1" = "DEVICEUNBLOCK" ]; then
		controlDeviceInternet "$option2" "UNBLOCK";
	elif [ "$option1" = "SETCREDENTIALS" ]; then
		setCredentials "$option2" "$option3";
	elif [ "$option1" = "DELETECREDENTIALS" ]; then
		deleteCredentials "$option2";
	else DisplayArguments
	fi
fi