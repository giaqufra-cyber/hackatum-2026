import { ContactShadows, Float, Html, OrbitControls, RoundedBox } from '@react-three/drei'
import { Canvas, useFrame } from '@react-three/fiber'
import { useRef, useState } from 'react'
import type { Mesh } from 'three'
import { grid3d } from '../data/mock'

// Data-driven 3D scene: each column is one data point (machine, roof panel, district...).
// Columns grow on load; hover shows the value. Swap grid3d for real data.

function Column({ x, z, h, delay }: { x: number; z: number; h: number; delay: number }) {
  const ref = useRef<Mesh>(null)
  const [hover, setHover] = useState(false)
  const start = useRef<number | null>(null)

  useFrame(({ clock }) => {
    if (!ref.current) return
    if (start.current === null) start.current = clock.elapsedTime
    const t = Math.min(1, Math.max(0, (clock.elapsedTime - start.current - delay) / 1.2))
    const eased = 1 - Math.pow(1 - t, 3)
    const height = Math.max(0.001, h * eased)
    ref.current.scale.y = height
    ref.current.position.y = height / 2
  })

  const hot = h > 2.2
  return (
    <group position={[x, 0, z]}>
      <RoundedBox
        ref={ref}
        args={[0.8, 1, 0.8]}
        radius={0.08}
        onPointerOver={(e) => {
          e.stopPropagation()
          setHover(true)
        }}
        onPointerOut={() => setHover(false)}
      >
        <meshStandardMaterial
          color={hover ? '#0f172a' : hot ? '#ff5f00' : '#94a3b8'}
          roughness={0.35}
          metalness={0.1}
        />
      </RoundedBox>
      {hover && (
        <Html position={[0, h + 0.5, 0]} center>
          <div className="rounded-md bg-ink px-2 py-1 text-xs font-medium text-white shadow">{h.toFixed(1)}</div>
        </Html>
      )}
    </group>
  )
}

export function Scene() {
  const n = grid3d.length
  return (
    <div className="h-[calc(100vh-9rem)] overflow-hidden rounded-2xl bg-gradient-to-b from-white to-slate-100 shadow-sm ring-1 ring-slate-200">
      <Canvas camera={{ position: [8, 7, 8], fov: 45 }} shadows dpr={[1, 2]}>
        <ambientLight intensity={0.5} />
        <directionalLight position={[6, 10, 4]} intensity={1.2} castShadow />
        <hemisphereLight args={['#ffffff', '#cbd5e1', 0.6]} />
        <Float speed={1} rotationIntensity={0.05} floatIntensity={0.2}>
          <group position={[-(n - 1) / 2, 0, -(n - 1) / 2]}>
            {grid3d.map((row, x) =>
              row.map((h, z) => <Column key={`${x}-${z}`} x={x} z={z} h={h} delay={(x + z) * 0.06} />),
            )}
          </group>
        </Float>
        <ContactShadows position={[0, -0.01, 0]} opacity={0.35} scale={14} blur={2.5} />
        <OrbitControls autoRotate autoRotateSpeed={0.6} enablePan={false} maxPolarAngle={Math.PI / 2.2} />
      </Canvas>
    </div>
  )
}
