package main

import (
	"bufio"
	"fmt"
	"math"
	"math/rand"
	"os"
	"os/exec"
	"strings"
	"sync"
	"time"
)

type FireMode int

const (
	ModeFullAuto FireMode = iota
	ModeBurst3
	ModeSemi
)

func (m FireMode) Label() string {
	switch m {
	case ModeFullAuto:
		return "FULL AUTO"
	case ModeBurst3:
		return "3-BURST"
	default:
		return "SEMI-AUTO"
	}
}

type Preset struct {
	Name       string
	RPM        float64
	MagSize    int
	ReloadSec  float64
	RecoilBase float64
}

var presets = []Preset{
	{Name: "M4A1", RPM: 800, MagSize: 30, ReloadSec: 2.0, RecoilBase: 1.0},
	{Name: "AK-47", RPM: 600, MagSize: 30, ReloadSec: 2.5, RecoilBase: 1.45},
	{Name: "MP5", RPM: 800, MagSize: 30, ReloadSec: 1.8, RecoilBase: 0.75},
	{Name: "MG42", RPM: 1200, MagSize: 100, ReloadSec: 4.0, RecoilBase: 1.6},
}

type Impact struct {
	X int
	Y int
}

type Simulator struct {
	mu sync.Mutex

	WeaponName     string
	RPM            float64
	MagSize        int
	CurrentAmmo    int
	ReloadDuration float64
	Mode           FireMode
	RecoilBase     float64

	Cooldown      float64
	ReloadTimer   float64
	IsReloading   bool
	TriggerHeld   bool
	BurstRemaining int
	SemiReady     bool

	RecoilHeat   float64
	TotalShots   int
	SimElapsed   float64
	Impacts      []Impact
	LastStatus   string
	rng          *rand.Rand
}

func NewSimulator(p Preset) *Simulator {
	return &Simulator{
		WeaponName:     p.Name,
		RPM:            p.RPM,
		MagSize:        p.MagSize,
		CurrentAmmo:    p.MagSize,
		ReloadDuration: p.ReloadSec,
		Mode:           ModeFullAuto,
		RecoilBase:     p.RecoilBase,
		SemiReady:      true,
		Impacts:        make([]Impact, 0, 80),
		LastStatus:     "READY",
		rng:            rand.New(rand.NewSource(time.Now().UnixNano())),
	}
}

func (s *Simulator) ApplyPreset(p Preset) {
	s.mu.Lock()
	defer s.mu.Unlock()

	s.WeaponName = p.Name
	s.RPM = p.RPM
	s.MagSize = p.MagSize
	s.CurrentAmmo = p.MagSize
	s.ReloadDuration = p.ReloadSec
	s.RecoilBase = p.RecoilBase
	s.IsReloading = false
	s.ReloadTimer = 0
	s.Cooldown = 0
	s.BurstRemaining = 0
	s.RecoilHeat = 0
	s.Impacts = s.Impacts[:0]
	s.LastStatus = fmt.Sprintf("LOADED %s", p.Name)
}

func (s *Simulator) CycleMode() {
	s.mu.Lock()
	defer s.mu.Unlock()

	s.Mode = (s.Mode + 1) % 3
	s.BurstRemaining = 0
	s.LastStatus = "MODE -> " + s.Mode.Label()
}

func (s *Simulator) StartReload() {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.IsReloading || s.CurrentAmmo >= s.MagSize {
		return
	}
	s.IsReloading = true
	s.ReloadTimer = s.ReloadDuration
	s.BurstRemaining = 0
	s.LastStatus = "RELOADING..."
}

func (s *Simulator) AdjustRPM(delta float64) {
	s.mu.Lock()
	defer s.mu.Unlock()

	s.RPM = math.Min(1800, math.Max(120, s.RPM+delta))
	s.LastStatus = fmt.Sprintf("RPM -> %.0f", s.RPM)
}

func (s *Simulator) Tick(dt float64) {
	s.mu.Lock()
	defer s.mu.Unlock()

	s.SimElapsed += dt

	// リコイルの自然減衰
	s.RecoilHeat = math.Max(0, s.RecoilHeat-dt*1.8)

	if s.IsReloading {
		s.ReloadTimer -= dt
		if s.ReloadTimer <= 0 {
			s.IsReloading = false
			s.ReloadTimer = 0
			s.CurrentAmmo = s.MagSize
			s.LastStatus = "RELOAD COMPLETE"
		}
		return
	}

	if s.Cooldown > 0 {
		s.Cooldown -= dt
	}

	// トリガー入力に応じたバースト／セミ／フルオート制御
	if s.TriggerHeld {
		switch s.Mode {
		case ModeFullAuto:
			if s.Cooldown <= 0 {
				s.tryFire()
			}
		case ModeBurst3:
			if s.BurstRemaining == 0 && s.SemiReady {
				s.BurstRemaining = 3
				s.SemiReady = false
			}
		case ModeSemi:
			if s.SemiReady && s.Cooldown <= 0 {
				s.tryFire()
				s.SemiReady = false
			}
		}
	} else {
		s.SemiReady = true
	}

	if s.BurstRemaining > 0 && s.Cooldown <= 0 {
		if s.tryFire() {
			s.BurstRemaining--
		} else {
			s.BurstRemaining = 0
		}
	}
}

func (s *Simulator) tryFire() bool {
	if s.CurrentAmmo <= 0 {
		s.IsReloading = true
		s.ReloadTimer = s.ReloadDuration
		s.LastStatus = "AUTO RELOAD"
		return false
	}

	interval := 60.0 / s.RPM
	s.CurrentAmmo--
	s.TotalShots++
	s.Cooldown += interval
	if s.Cooldown < 0 {
		s.Cooldown = 0
	}

	// 着弾位置（25x11 ターゲットグリッド内、中心 (12, 5) 基準）
	spread := (0.6 + s.RecoilHeat*1.9) * s.RecoilBase
	dx := int(math.Round(s.rng.NormFloat64() * spread * 1.4))
	dy := int(math.Round(s.rng.NormFloat64() * spread * 0.8))
	ix := int(math.Min(24, math.Max(0, float64(12+dx))))
	iy := int(math.Min(10, math.Max(0, float64(5+dy))))

	s.Impacts = append(s.Impacts, Impact{X: ix, Y: iy})
	if len(s.Impacts) > 60 {
		s.Impacts = s.Impacts[len(s.Impacts)-60:]
	}

	s.RecoilHeat = math.Min(3.5, s.RecoilHeat+0.28*s.RecoilBase)
	s.LastStatus = fmt.Sprintf("BANG! #%d", s.TotalShots)

	if s.CurrentAmmo == 0 {
		s.IsReloading = true
		s.ReloadTimer = s.ReloadDuration
		s.LastStatus = "MAG EMPTY -> RELOAD"
	}
	return true
}

func renderBar(ratio float64, width int) string {
	if ratio < 0 {
		ratio = 0
	}
	if ratio > 1 {
		ratio = 1
	}
	filled := int(math.Round(ratio * float64(width)))
	return "[" + strings.Repeat("█", filled) + strings.Repeat("·", width-filled) + "]"
}

func (s *Simulator) Render() {
	s.mu.Lock()
	defer s.mu.Unlock()

	rps := s.RPM / 60.0
	effectiveRPM := 0.0
	if s.SimElapsed > 0.1 {
		effectiveRPM = (float64(s.TotalShots) / s.SimElapsed) * 60.0
	}

	// ターゲットマップ作成
	grid := make([][]rune, 11)
	for y := 0; y < 11; y++ {
		grid[y] = make([]rune, 25)
		for x := 0; x < 25; x++ {
			if x == 12 && y == 5 {
				grid[y][x] = '+'
			} else if math.Abs(float64(x-12)) <= 3 && math.Abs(float64(y-5)) <= 2 {
				grid[y][x] = 'o'
			} else {
				grid[y][x] = '.'
			}
		}
	}
	for _, imp := range s.Impacts {
		grid[imp.Y][imp.X] = '*'
	}

	var sb strings.Builder
	sb.WriteString("\033[H\033[2J") // 画面クリア＋カーソル先頭
	sb.WriteString("====================================================================\n")
	sb.WriteString(fmt.Sprintf("  TACTICAL ROF SIMULATOR (Go TUI)   |   WEAPON: %-8s  MODE: %s\n", s.WeaponName, s.Mode.Label()))
	sb.WriteString("====================================================================\n")
	sb.WriteString(fmt.Sprintf("  RPM: %6.0f   RPS: %5.2f   EFF.RPM: %6.1f   TOTAL SHOTS: %d\n", s.RPM, rps, effectiveRPM, s.TotalShots))

	ammoRatio := float64(s.CurrentAmmo) / float64(s.MagSize)
	if s.IsReloading {
		prog := 1.0 - (s.ReloadTimer / s.ReloadDuration)
		sb.WriteString(fmt.Sprintf("  RELOAD: %s %5.1f%%\n", renderBar(prog, 32), prog*100))
	} else {
		sb.WriteString(fmt.Sprintf("  AMMO  : %s %3d / %3d\n", renderBar(ammoRatio, 32), s.CurrentAmmo, s.MagSize))
	}

	sb.WriteString(fmt.Sprintf("  RECOIL: %s %.2f   STATUS: %s\n", renderBar(s.RecoilHeat/3.5, 32), s.RecoilHeat, s.LastStatus))
	sb.WriteString("--------------------------------------------------------------------\n")
	sb.WriteString("  TARGET GROUPING MAP (+ Center, o Zone, * Impact)                 \n")
	sb.WriteString("  ┌─────────────────────────┐\n")
	for y := 0; y < 11; y++ {
		sb.WriteString("  │")
		for x := 0; x < 25; x++ {
			sb.WriteRune(grid[y][x])
		}
		sb.WriteString("│\n")
	}
	sb.WriteString("  └─────────────────────────┘\n")
	sb.WriteString("--------------------------------------------------------------------\n")
	sb.WriteString("  CONTROLS (Enterで確定):\n")
	sb.WriteString("   [f] 連射トグル(ON/OFF)  [s] 単発/1バースト発射  [r] リロード\n")
	sb.WriteString("   [m] 発射モード切替      [+] RPM +50  [-] RPM -50\n")
	sb.WriteString("   [1] M4A1  [2] AK-47  [3] MP5  [4] MG42   [q] 終了\n")
	sb.WriteString("====================================================================\n")
	sb.WriteString("> コマンド入力: ")

	fmt.Print(sb.String())
}

func main() {
	sim := NewSimulator(presets[0])
	done := make(chan struct{})

	// 入力読み取りゴルーチン
	go func() {
		scanner := bufio.NewScanner(os.Stdin)
		for scanner.Scan() {
			cmd := strings.TrimSpace(strings.ToLower(scanner.Text()))
			switch cmd {
			case "f":
				sim.mu.Lock()
				sim.TriggerHeld = !sim.TriggerHeld
				if sim.TriggerHeld {
					sim.LastStatus = "TRIGGER LOCKED (AUTO)"
				} else {
					sim.LastStatus = "TRIGGER RELEASED"
				}
				sim.mu.Unlock()
			case "s":
				sim.mu.Lock()
				if sim.Mode == ModeBurst3 {
					sim.BurstRemaining = 3
				} else {
					sim.SemiReady = true
					sim.tryFire()
				}
				sim.mu.Unlock()
			case "r":
				sim.StartReload()
			case "m":
				sim.CycleMode()
			case "+", "up":
				sim.AdjustRPM(50)
			case "-", "down":
				sim.AdjustRPM(-50)
			case "1":
				sim.ApplyPreset(presets[0])
			case "2":
				sim.ApplyPreset(presets[1])
			case "3":
				sim.ApplyPreset(presets[2])
			case "4":
				sim.ApplyPreset(presets[3])
			case "q", "quit", "exit":
				close(done)
				return
			}
		}
	}()

	ticker := time.NewTicker(20 * time.Millisecond)
	defer ticker.Stop()

	last := time.Now()
	for {
		select {
		case <-done:
			// ターミナル表示リセット
			_ = exec.Command("clear").Run()
			fmt.Println("シミュレーションを終了しました。")
			return
		case now := <-ticker.C:
			dt := now.Sub(last).Seconds()
			last = now
			sim.Tick(dt)
			sim.Render()
		}
	}
}
