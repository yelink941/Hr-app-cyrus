import { useEffect, useMemo, useState } from "react";
import { Circle, MapContainer, Marker, TileLayer, useMap, useMapEvents } from "react-leaflet";
import L from "leaflet";
import "leaflet/dist/leaflet.css";

const markerIcon = new L.Icon({
  iconUrl: "https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/images/marker-icon.png",
  iconRetinaUrl: "https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/images/marker-icon-2x.png",
  shadowUrl: "https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/images/marker-shadow.png",
  iconSize: [25, 41], iconAnchor: [12, 41], popupAnchor: [1, -34], shadowSize: [41, 41]
});

function MapClick({ onPick }) {
  useMapEvents({ click(event) { onPick({ lat: event.latlng.lat, lng: event.latlng.lng }); } });
  return null;
}
function Recenter({ position }) {
  const map = useMap();
  useEffect(() => { map.setView(position, Math.max(map.getZoom(), 16)); }, [map, position]);
  return null;
}

export default function OfficeMapPicker({ initialLatitude, initialLongitude, initialRadius = 100, onClose, onSave }) {
  const hasInitial = initialLatitude !== null && initialLatitude !== undefined && initialLongitude !== null && initialLongitude !== undefined && Number.isFinite(Number(initialLatitude)) && Number.isFinite(Number(initialLongitude));
  const [position, setPosition] = useState(hasInitial ? { lat: Number(initialLatitude), lng: Number(initialLongitude) } : { lat: 16.8661, lng: 96.1951 });
  const [mapStyle, setMapStyle] = useState("street");
  const [radius, setRadius] = useState(Number(initialRadius) || 100);
  const [query, setQuery] = useState("");
  const [results, setResults] = useState([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [locating, setLocating] = useState(false);
  const [saving, setSaving] = useState(false);
  const center = useMemo(() => [position.lat, position.lng], [position]);

  useEffect(() => {
    if (!query.trim()) { setResults([]); return; }
    const timer = setTimeout(async () => {
      setLoading(true); setError("");
      try {
        const response = await fetch("https://nominatim.openstreetmap.org/search?format=jsonv2&limit=5&q=" + encodeURIComponent(query.trim()), { headers: { Accept: "application/json" } });
        if (!response.ok) throw new Error("Address search is temporarily unavailable.");
        const data = await response.json(); setResults(data);
        if (!data.length) setError("No matching places found.");
      } catch (e) { setError(e.message || "Could not search this address."); }
      finally { setLoading(false); }
    }, 800);
    return () => clearTimeout(timer);
  }, [query]);

  const useMyLocation = () => {
    if (!navigator.geolocation) { setError("This device does not support GPS."); return; }
    setLocating(true); setError("");
    navigator.geolocation.getCurrentPosition(
      p => { setPosition({ lat: p.coords.latitude, lng: p.coords.longitude }); setLocating(false); },
      e => { setError(e.code === 1 ? "Location permission denied." : "Could not get your current location."); setLocating(false); },
      { enableHighAccuracy: true, timeout: 15000, maximumAge: 0 }
    );
  };

  const save = async () => {
    setSaving(true);
    try { await onSave({ latitude: position.lat, longitude: position.lng, radius }); }
    finally { setSaving(false); }
  };

  return <div className="office-map-backdrop" role="dialog" aria-modal="true" aria-label="Choose office location">
    <section className="office-map-dialog">
      <header className="office-map-head"><div><span>OFFICE SETTINGS</span><h2>Choose office location</h2><p>Click the map or drag the marker to set the exact office position.</p></div><button type="button" className="x" onClick={onClose} aria-label="Close">×</button></header>
      <div className="office-map-search"><input value={query} onChange={e => setQuery(e.target.value)} placeholder="Search office address or place..." aria-label="Search office address"/><button type="button" className="secondary" onClick={useMyLocation} disabled={locating}>{locating ? "Locating…" : "Use my location"}</button></div>
      {(loading || error || results.length > 0) && <div className="office-map-results">{loading && <p>Searching…</p>}{error && <p>{error}</p>}{results.map(item => <button type="button" key={item.place_id} onClick={() => { setPosition({ lat: Number(item.lat), lng: Number(item.lon) }); setQuery(item.display_name); setResults([]); }}>{item.display_name}</button>)}</div>}
      <div className="office-map-style-control"><span>Map style</span><div role="group" aria-label="Map style">{[{ value: "street", label: "Street" }, { value: "satellite", label: "Satellite" }, { value: "hybrid", label: "Hybrid" }].map(option => <button key={option.value} type="button" className={mapStyle === option.value ? "active" : ""} aria-pressed={mapStyle === option.value} onClick={() => setMapStyle(option.value)}>{option.label}</button>)}</div></div>
      <MapContainer center={center} zoom={hasInitial ? 16 : 12} scrollWheelZoom className="office-leaflet-map">
        {mapStyle === "street" && <TileLayer attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors' url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png"/>}
        {(mapStyle === "satellite" || mapStyle === "hybrid") && <TileLayer attribution='Imagery &copy; Esri, Maxar, Earthstar Geographics, and the GIS User Community' url="https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}" maxZoom={19}/>}
        {mapStyle === "hybrid" && <TileLayer attribution='Labels &copy; Esri' url="https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}" maxZoom={19}/>} 
        <MapClick onPick={setPosition}/><Recenter position={center}/>
        <Marker position={center} icon={markerIcon} draggable eventHandlers={{ dragend: e => { const p = e.target.getLatLng(); setPosition({ lat: p.lat, lng: p.lng }); } }}/>
        <Circle center={center} radius={radius} pathOptions={{ color: "#5268d8", fillColor: "#5268d8", fillOpacity: 0.13 }}/>
      </MapContainer>
      <div className="office-map-details"><div><small>LATITUDE</small><b>{position.lat.toFixed(7)}</b></div><div><small>LONGITUDE</small><b>{position.lng.toFixed(7)}</b></div><label>Allowed radius<select value={radius} onChange={e => setRadius(Number(e.target.value))}><option value="50">50 meters</option><option value="100">100 meters</option><option value="200">200 meters</option><option value="300">300 meters</option><option value="500">500 meters</option></select></label></div>
      <p className="office-map-note">Employees can check in and check out only when they are within the allowed distance from this office. Map imagery and attribution are provided by the selected map provider.</p>
      <footer className="modal-actions"><button type="button" className="secondary" onClick={onClose}>Cancel</button><button type="button" className="primary" onClick={save} disabled={saving}>{saving ? "Saving…" : "Use this office location"}</button></footer>
    </section>
  </div>;
}
