package runtime

import "internal/cpu"

// SFAARM64Features reports Go's initialized CPU flags, not the platform's advertised flags.
func SFAARM64Features() (aes, pmull bool) {
	return cpu.ARM64.HasAES, cpu.ARM64.HasPMULL
}
