# Prints this laptop's Wi-Fi / LAN address (for example 192.168.1.20), or nothing if there is none.
$ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
  Where-Object { $_.IPAddress -match '^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[01])\.)' } |
  Select-Object -First 1
if ($ip) { $ip.IPAddress }
