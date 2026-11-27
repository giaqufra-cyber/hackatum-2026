import React from 'react'
import {
  AbsoluteFill,
  Easing,
  interpolate,
  OffthreadVideo,
  Sequence,
  spring,
  staticFile,
  useCurrentFrame,
  useVideoConfig,
} from 'remotion'
import { content } from './content'

const FONT = "Inter, 'Helvetica Neue', Arial, sans-serif"

const FadeUp: React.FC<{ children: React.ReactNode; delay?: number }> = ({ children, delay = 0 }) => {
  const frame = useCurrentFrame()
  const { fps } = useVideoConfig()
  const s = spring({ frame: frame - delay, fps, config: { damping: 200 } })
  return <div style={{ opacity: s, transform: `translateY(${(1 - s) * 40}px)` }}>{children}</div>
}

const Title: React.FC = () => {
  const frame = useCurrentFrame()
  const bar = interpolate(frame, [0, 30], [0, 1], { extrapolateRight: 'clamp', easing: Easing.out(Easing.cubic) })
  return (
    <AbsoluteFill style={{ background: '#0f172a', justifyContent: 'center', padding: 140, fontFamily: FONT }}>
      <div style={{ height: 12, width: 220 * bar, background: content.brand, borderRadius: 6, marginBottom: 40 }} />
      <FadeUp delay={8}>
        <div style={{ color: 'white', fontSize: 130, fontWeight: 700, letterSpacing: -3 }}>{content.project}</div>
      </FadeUp>
      <FadeUp delay={18}>
        <div style={{ color: '#cbd5e1', fontSize: 52, marginTop: 20 }}>{content.tagline}</div>
      </FadeUp>
      <FadeUp delay={30}>
        <div style={{ color: '#64748b', fontSize: 34, marginTop: 60 }}>{content.team}</div>
      </FadeUp>
    </AbsoluteFill>
  )
}

const Problem: React.FC = () => (
  <AbsoluteFill style={{ background: 'white', justifyContent: 'center', alignItems: 'center', fontFamily: FONT }}>
    <FadeUp>
      <div style={{ fontSize: 220, fontWeight: 800, color: content.brand, textAlign: 'center' }}>{content.problem.stat}</div>
    </FadeUp>
    <FadeUp delay={12}>
      <div style={{ fontSize: 56, color: '#0f172a', textAlign: 'center', maxWidth: 1300 }}>{content.problem.line}</div>
    </FadeUp>
  </AbsoluteFill>
)

const Demo: React.FC = () => {
  const frame = useCurrentFrame()
  const scale = interpolate(frame, [0, 25], [0.92, 1], { extrapolateRight: 'clamp', easing: Easing.out(Easing.cubic) })
  return (
    <AbsoluteFill style={{ background: '#e2e8f0', justifyContent: 'center', alignItems: 'center', fontFamily: FONT }}>
      <div
        style={{
          width: 1600,
          height: 900,
          transform: `scale(${scale})`,
          borderRadius: 24,
          overflow: 'hidden',
          boxShadow: '0 40px 120px rgba(15,23,42,0.35)',
          background: '#0f172a',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        {content.hasDemo ? (
          <OffthreadVideo src={staticFile('demo.mp4')} style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
        ) : (
          <div style={{ color: '#94a3b8', fontSize: 44, textAlign: 'center' }}>
            Put your screen recording in video/public/demo.mp4
            <br />
            and set hasDemo: true in src/content.ts
          </div>
        )}
      </div>
    </AbsoluteFill>
  )
}

const Count: React.FC<{ value: number; suffix: string; label: string; delay: number }> = ({ value, suffix, label, delay }) => {
  const frame = useCurrentFrame()
  const p = interpolate(frame - delay, [0, 40], [0, 1], { extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing: Easing.out(Easing.cubic) })
  const decimals = Number.isInteger(value) ? 0 : 1
  return (
    <div style={{ textAlign: 'center', opacity: p }}>
      <div style={{ fontSize: 130, fontWeight: 800, color: content.brand }}>
        {(value * p).toFixed(decimals)}
        {suffix}
      </div>
      <div style={{ fontSize: 40, color: '#334155' }}>{label}</div>
    </div>
  )
}

const Numbers: React.FC = () => (
  <AbsoluteFill style={{ background: 'white', justifyContent: 'center', alignItems: 'center', fontFamily: FONT }}>
    <div style={{ display: 'flex', gap: 140 }}>
      {content.numbers.map((n, i) => (
        <Count key={n.label} {...n} delay={i * 12} />
      ))}
    </div>
  </AbsoluteFill>
)

const Closing: React.FC = () => (
  <AbsoluteFill style={{ background: content.brand, justifyContent: 'center', alignItems: 'center', fontFamily: FONT }}>
    <FadeUp>
      <div style={{ color: 'white', fontSize: 110, fontWeight: 800 }}>{content.project}</div>
    </FadeUp>
    <FadeUp delay={12}>
      <div style={{ color: 'white', fontSize: 52, marginTop: 24, opacity: 0.9 }}>{content.closing}</div>
    </FadeUp>
  </AbsoluteFill>
)

export const SCENES = (fps: number) => [
  { el: <Title />, s: 4 },
  { el: <Problem />, s: 5 },
  { el: <Demo />, s: content.demoSeconds },
  { el: <Numbers />, s: 6 },
  { el: <Closing />, s: 4 },
].map((x) => ({ ...x, frames: Math.round(x.s * fps) }))

export const DemoVideo: React.FC = () => {
  const { fps } = useVideoConfig()
  let from = 0
  return (
    <AbsoluteFill>
      {SCENES(fps).map((scene, i) => {
        const seq = (
          <Sequence key={i} from={from} durationInFrames={scene.frames}>
            {scene.el}
          </Sequence>
        )
        from += scene.frames
        return seq
      })}
    </AbsoluteFill>
  )
}
