package main

/*
#cgo windows,amd64 LDFLAGS: -L${SRCDIR}/../../sdk/lib/windows-x64 -lidentixia_face
#cgo windows,arm64 LDFLAGS: -L${SRCDIR}/../../sdk/lib/windows-arm64 -lidentixia_face
#cgo linux,amd64 LDFLAGS: -L${SRCDIR}/../../sdk/lib/linux-x86_64 -lidentixia_face -Wl,-rpath,${SRCDIR}/../../sdk/lib/linux-x86_64
#cgo linux,arm64 LDFLAGS: -L${SRCDIR}/../../sdk/lib/linux-aarch64 -lidentixia_face -Wl,-rpath,${SRCDIR}/../../sdk/lib/linux-aarch64
#cgo darwin,arm64 LDFLAGS: -L${SRCDIR}/../../sdk/lib/macos-arm64 -lidentixia_face -Wl,-rpath,${SRCDIR}/../../sdk/lib/macos-arm64
#cgo darwin,amd64 LDFLAGS: -L${SRCDIR}/../../sdk/lib/macos-x86_64 -lidentixia_face -Wl,-rpath,${SRCDIR}/../../sdk/lib/macos-x86_64
*/
import "C"
