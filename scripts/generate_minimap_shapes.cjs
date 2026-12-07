// Generate the polygon textures used only by the minimap.
const { writeFileSync } = require("node:fs")
const { resolve } = require("node:path")

const size = 256
const edge = 0.96875
const media = resolve(__dirname, "../Media")
const ramp = value => Math.min(1, Math.max(0, value))

function generate() {
  const kinds = ["mask", "border", "sheen", "glow", "ring"]
  const textures = kinds.map(() => Buffer.alloc(18 + size * size * 4))

  for (const texture of textures) {
    texture[2] = 2 // Uncompressed true-color TGA.
    texture.writeUInt16LE(size, 12)
    texture.writeUInt16LE(size, 14)
    texture[16] = 32
    texture[17] = 0x28 // Top-left origin, eight bits of alpha.
  }

  for (let row = 0; row < size; row++) {
    const y = 1 - (row + 0.5) * 2 / size
    for (let col = 0; col < size; col++) {
      const x = (col + 0.5) * 2 / size - 1
      const dx = Math.abs(x)
      const dy = Math.abs(y)
      const projection = Math.max(dx, dy, (dx + dy) / Math.SQRT2)
      const distance = (edge - projection) * size / 2
      const inside = ramp(distance + 0.5)
      const coverage = [
        inside,
        inside * ramp(2.4 - distance),
        inside * ramp(y) * 0.55,
        ramp(1 - Math.abs(distance) / 10) ** 2,
        inside * ramp(4.5 - distance),
      ]
      const pixel = 18 + (row * size + col) * 4
      for (let i = 0; i < textures.length; i++) {
        const alpha = Math.round(255 * coverage[i])
        const color = kinds[i] === "mask" ? alpha : 255
        textures[i].fill(color, pixel, pixel + 3)
        textures[i][pixel + 3] = alpha
      }
    }
  }

  for (let i = 0; i < kinds.length; i++) {
    writeFileSync(resolve(media, `minimap_8_${kinds[i]}.tga`), textures[i])
  }
}

generate()
