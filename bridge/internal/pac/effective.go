package pac

import (
	"os/exec"
	"strings"
)

// Warning reports why macOS is not using the PAC served at pacURL, or "" if it is.
//
// `networksetup` stores the PAC per network service, but macOS only applies the
// settings of the primary one. While another VPN is primary, ours are ignored.
func Warning(pacURL string) string {
	proxy, err := exec.Command("/usr/sbin/scutil", "--proxy").Output()
	if err != nil || usesPAC(string(proxy), pacURL) {
		return ""
	}
	vpns, _ := exec.Command("/usr/sbin/scutil", "--nc", "list").Output()
	return warningText(connectedVPNs(string(vpns)))
}

func usesPAC(scutilProxy, pacURL string) bool {
	enabled, matches := false, false
	for _, line := range strings.Split(scutilProxy, "\n") {
		key, value, ok := strings.Cut(strings.TrimSpace(line), " : ")
		if !ok {
			continue
		}
		switch key {
		case "ProxyAutoConfigEnable":
			enabled = value == "1"
		case "ProxyAutoConfigURLString":
			// A "?v=" suffix is added when domain rules are reloaded.
			base, _, _ := strings.Cut(value, "?")
			matches = base == pacURL
		}
	}
	return enabled && matches
}

// connectedVPNs returns the quoted names of connected entries in `scutil --nc list`.
func connectedVPNs(ncList string) []string {
	var names []string
	for _, line := range strings.Split(ncList, "\n") {
		if !strings.Contains(line, "(Connected)") {
			continue
		}
		if parts := strings.Split(line, `"`); len(parts) >= 3 {
			names = append(names, parts[1])
		}
	}
	return names
}

func warningText(vpns []string) string {
	if len(vpns) > 0 {
		return "Traffic is not going through Tadar: another VPN is connected (" +
			strings.Join(vpns, ", ") + "). Disconnect it to use your domain list."
	}
	return "Traffic is not going through Tadar: macOS is not using its proxy settings. " +
		"Disconnect any other VPN or proxy app, then reconnect."
}
