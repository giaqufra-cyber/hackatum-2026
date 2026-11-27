import { useEffect, useState } from 'react'
import { CircleMarker, MapContainer, Popup, TileLayer } from 'react-leaflet'
import * as mock from '../data/mock'
import { api } from '../lib/api'

// Munich map with data-driven markers (radius = score). Free OpenStreetMap tiles, no API key.
export function MapView() {
  const [places, setPlaces] = useState(mock.places)
  useEffect(() => {
    api.places().then(setPlaces)
  }, [])

  return (
    <div className="h-[calc(100vh-9rem)] overflow-hidden rounded-2xl shadow-sm ring-1 ring-slate-200">
      <MapContainer center={[48.18, 11.6]} zoom={11} className="h-full w-full">
        <TileLayer
          attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
          url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png"
        />
        {places.map((p) => (
          <CircleMarker
            key={p.name}
            center={[p.lat, p.lng]}
            radius={6 + p.score / 8}
            pathOptions={{ color: '#ff5f00', fillColor: '#ff5f00', fillOpacity: 0.45 }}
          >
            <Popup>
              <strong>{p.name}</strong>
              <br />
              Score: {p.score}
            </Popup>
          </CircleMarker>
        ))}
      </MapContainer>
    </div>
  )
}
