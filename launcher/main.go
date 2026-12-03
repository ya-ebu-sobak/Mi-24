//go:build windows

// Лаунчер Ми-24: окно с кнопкой «Играть».
// Ищет игру рядом с собой (Mi24.exe), запускает и закрывается.
// Только стандартная библиотека: WinAPI через syscall.
package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"unsafe"
)

var (
	user32   = syscall.NewLazyDLL("user32.dll")
	gdi32    = syscall.NewLazyDLL("gdi32.dll")
	kernel32 = syscall.NewLazyDLL("kernel32.dll")

	procRegisterClassEx = user32.NewProc("RegisterClassExW")
	procCreateWindowEx  = user32.NewProc("CreateWindowExW")
	procDefWindowProc   = user32.NewProc("DefWindowProcW")
	procShowWindow      = user32.NewProc("ShowWindow")
	procGetMessage      = user32.NewProc("GetMessageW")
	procTranslateMsg    = user32.NewProc("TranslateMessage")
	procDispatchMessage = user32.NewProc("DispatchMessageW")
	procPostQuitMessage = user32.NewProc("PostQuitMessage")
	procDestroyWindow   = user32.NewProc("DestroyWindow")
	procSendMessage     = user32.NewProc("SendMessageW")
	procMessageBox      = user32.NewProc("MessageBoxW")
	procGetClientRect   = user32.NewProc("GetClientRect")
	procAdjustWindowRect = user32.NewProc("AdjustWindowRect")
	procSetBkMode       = gdi32.NewProc("SetBkMode")
	procSetTextColor    = gdi32.NewProc("SetTextColor")
	procCreateSolidBrush = gdi32.NewProc("CreateSolidBrush")
	procCreateFont      = gdi32.NewProc("CreateFontW")
	procFillRect        = user32.NewProc("FillRect")
	procGetModuleHandle = kernel32.NewProc("GetModuleHandleW")
	procSetProcessDPIAware = user32.NewProc("SetProcessDPIAware")
)

const (
	WS_CHILD    = 0x40000000
	WS_VISIBLE  = 0x10000000
	WS_TABSTOP  = 0x00010000
	WS_CAPTION  = 0x00C00000
	WS_SYSMENU  = 0x00080000
	WS_MINIMIZEBOX = 0x00020000
	BS_DEFPUSHBUTTON = 0x00000001
	SS_CENTER   = 0x00000001

	CW_USEDEFAULT = uintptr(0x80000000)

	WM_DESTROY        = 0x0002
	WM_ERASEBKGND     = 0x0014
	WM_COMMAND        = 0x0111
	WM_SETFONT        = 0x0030
	WM_CTLCOLORSTATIC = 0x0138

	MB_OK        = 0x00000000
	MB_ICONERROR = 0x00000010
	SW_SHOW      = 5
	TRANSPARENT  = 1
	CLEARTYPE    = 4
)

// Идентификаторы контролов (HMENU).
const (
	idPlay = 1001
	idExit = 1002
)

type POINT struct{ X, Y int32 }
type RECT struct{ Left, Top, Right, Bottom int32 }
type MSG struct {
	Hwnd    uintptr
	Message uint32
	WParam  uintptr
	LParam  uintptr
	Time    uint32
	Pt      POINT
}
type WNDCLASSEXW struct {
	CbSize        uint32
	Style         uint32
	LpfnWndProc   uintptr
	CbClsExtra    int32
	CbWndExtra    int32
	HInstance     syscall.Handle
	HIcon         uintptr
	HCursor       uintptr
	HbrBackground uintptr
	LpszMenuName  uintptr
	LpszClassName uintptr
	HIconSm       uintptr
}

var (
	hwndMain uintptr
	brushBg  uintptr
	fontBig  uintptr
	fontUi   uintptr
	gamePath string
)

func utf16ptr(s string) uintptr {
	p, _ := syscall.UTF16PtrFromString(s)
	return uintptr(unsafe.Pointer(p))
}

// findGame ищет Mi24.exe рядом с лаунчером: рядом с ним, в build/ рядом и в ../build (раскладка репозитория).
func findGame() (string, bool) {
	exe, err := os.Executable()
	if err != nil {
		return "", false
	}
	dir := filepath.Dir(exe)
	for _, c := range []string{
		filepath.Join(dir, "Mi24.exe"),
		filepath.Join(dir, "build", "Mi24.exe"),
		filepath.Join(dir, "..", "build", "Mi24.exe"),
	} {
		if st, err := os.Stat(c); err == nil && !st.IsDir() {
			return c, true
		}
	}
	return "", false
}

func onPlay() {
	if gamePath == "" {
		procMessageBox.Call(hwndMain,
			utf16ptr("Mi24.exe не найден рядом с лаунчером.\n\nПоложите лаунчер рядом с игрой (или в папку репозитория) и запустите снова."),
			utf16ptr("Ми-24"), MB_OK|MB_ICONERROR)
		return
	}
	cmd := exec.Command(gamePath)
	cmd.Dir = filepath.Dir(gamePath)
	if err := cmd.Start(); err != nil {
		procMessageBox.Call(hwndMain,
			utf16ptr(fmt.Sprintf("Не удалось запустить игру:\n%v", err)),
			utf16ptr("Ми-24"), MB_OK|MB_ICONERROR)
		return
	}
	procDestroyWindow.Call(hwndMain)
}

func wndProc(h, m, w, l uintptr) uintptr {
	switch m {
	case WM_ERASEBKGND:
		var rc RECT
		procGetClientRect.Call(h, uintptr(unsafe.Pointer(&rc)))
		procFillRect.Call(w, uintptr(unsafe.Pointer(&rc)), brushBg)
		return 1
	case WM_CTLCOLORSTATIC:
		procSetBkMode.Call(w, TRANSPARENT)
		procSetTextColor.Call(w, 0x0000A5FF) // янтарный (BGR)
		return brushBg
	case WM_COMMAND:
		switch uint32(w & 0xFFFF) {
		case idPlay:
			onPlay()
		case idExit:
			procPostQuitMessage.Call(0)
		}
		return 0
	case WM_DESTROY:
		procPostQuitMessage.Call(0)
		return 0
	}
	r, _, _ := procDefWindowProc.Call(h, m, w, l)
	return r
}

func makeFont(h, weight int32) uintptr {
	hf, _, _ := procCreateFont.Call(
		uintptr(h), 0, 0, 0, uintptr(weight),
		0, 0, 0,
		0, // DEFAULT_CHARSET
		0, 0,
		CLEARTYPE,
		0,
		utf16ptr("Segoe UI"),
	)
	return hf
}

func addControl(text, class string, style uintptr, x, y, w, h int32, id, font uintptr) uintptr {
	hw, _, _ := procCreateWindowEx.Call(
		0, utf16ptr(class), utf16ptr(text),
		WS_CHILD|WS_VISIBLE|WS_TABSTOP|style,
		uintptr(x), uintptr(y), uintptr(w), uintptr(h), hwndMain, id, hInst, 0,
	)
	procSendMessage.Call(hw, WM_SETFONT, font, 1)
	return hw
}

var hInst uintptr

func main() {
	gamePath, _ = findGame()

	procSetProcessDPIAware.Call()
	hInst, _, _ = procGetModuleHandle.Call(0)
	brushBg, _, _ = procCreateSolidBrush.Call(0x00402A14) // тёмно-зелёный (BGR: 20,42,0)
	fontBig = makeFont(46, 700)
	fontUi = makeFont(19, 400)

	const clsName = "Mi24LauncherWnd"
	wc := WNDCLASSEXW{
		CbSize:        uint32(unsafe.Sizeof(WNDCLASSEXW{})),
		LpfnWndProc:   syscall.NewCallback(wndProc),
		HInstance:     syscall.Handle(hInst),
		HbrBackground: brushBg,
		LpszClassName: utf16ptr(clsName),
	}
	procRegisterClassEx.Call(uintptr(unsafe.Pointer(&wc)))

	clientW, clientH := int32(440), int32(280)
	var rc RECT
	rc.Right, rc.Bottom = clientW, clientH
	procAdjustWindowRect.Call(uintptr(unsafe.Pointer(&rc)), WS_CAPTION|WS_SYSMENU|WS_MINIMIZEBOX, 0)
	winW := rc.Right - rc.Left
	winH := rc.Bottom - rc.Top

	hw, _, _ := procCreateWindowEx.Call(
		0, utf16ptr(clsName), utf16ptr("Ми-24 — Лаунчер"),
		WS_CAPTION|WS_SYSMENU|WS_MINIMIZEBOX|WS_VISIBLE,
		CW_USEDEFAULT, CW_USEDEFAULT, uintptr(winW), uintptr(winH),
		0, 0, hInst, 0,
	)
	hwndMain = hw

	w := clientW
	addControl("МИ-24", "STATIC", SS_CENTER, 20, 16, w-40, 62, 0, fontBig)
	addControl("Симулятор вертолёта · кооп на двоих", "STATIC", SS_CENTER, 20, 84, w-40, 24, 0, fontUi)

	status := "Готов к запуску"
	if gamePath == "" {
		status = "Игра не найдена: положите Mi24.exe рядом с лаунчером"
	}
	addControl(status, "STATIC", SS_CENTER, 20, 124, w-40, 24, 0, fontUi)

	const btnW, btnH = int32(160), int32(46)
	addControl("ИГРАТЬ", "BUTTON", BS_DEFPUSHBUTTON, (w-btnW)/2, 166, btnW, btnH, idPlay, fontUi)
	addControl("ВЫХОД", "BUTTON", 0, (w-btnW)/2+btnW+18, 166, btnW, btnH, idExit, fontUi)

	procShowWindow.Call(hw, SW_SHOW)

	var msg MSG
	for {
		r, _, _ := procGetMessage.Call(uintptr(unsafe.Pointer(&msg)), 0, 0, 0)
		if r == 0 || int32(r) == -1 {
			break
		}
		procTranslateMsg.Call(uintptr(unsafe.Pointer(&msg)))
		procDispatchMessage.Call(uintptr(unsafe.Pointer(&msg)))
	}
}
