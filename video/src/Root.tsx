import React from 'react'
import { Composition } from 'remotion'
import { DemoVideo, SCENES } from './DemoVideo'

const FPS = 30
const total = SCENES(FPS).reduce((sum, s) => sum + s.frames, 0)

export const RemotionRoot: React.FC = () => (
  <Composition id="DemoVideo" component={DemoVideo} durationInFrames={total} fps={FPS} width={1920} height={1080} />
)
