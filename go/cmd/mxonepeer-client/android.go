//go:build android

package main

// Android 不让普通应用使用 netlink 列出网卡。这个包在 net.Interfaces
// 失败时改用本机出口地址，并接上 Android 的 DNS。
import _ "tailscale.com/feature/androidbin"
