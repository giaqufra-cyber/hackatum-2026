# 06 · Weather and soil data for the care advisor

**Recommendation:** use **Open-Meteo** (free for non-commercial use, no API key, CC BY 4.0, includes FAO reference evapotranspiration and soil moisture, and serves DWD ICON forecasts). Windy's API is not suitable.

### Open-Meteo
- **Docs:** https://open-meteo.com/en/docs · DWD ICON model: https://open-meteo.com/en/docs/dwd-api · ET0 announcement: https://openmeteo.substack.com/p/reference-evapotranspiration-for
- **Lang:** EN · **Confidence:** official (provider documentation)
- **Variables we need:** `precipitation`, `temperature_2m_max`, `et0_fao_evapotranspiration` (daily, mm), `soil_moisture_9_to_27cm` / `soil_moisture_27_to_81cm`, `wind_gusts_10m_max`.
- **Says:** ET0 forecasts are free for non-commercial use without an API key; ET0 is the right variable for irrigation, unlike the model's own evapotranspiration, which depends on assumed vegetation and soil water. Data licence CC BY 4.0 (attribute Open-Meteo).
- **Use:** daily job for each tree: rain of the last 7 days, ET0 balance, heat and wind gust alerts.

### Windy
- **Pricing:** https://api.windy.com/point-forecast/pricing
- **Lang:** EN · **Confidence:** official
- **Says:** the free testing key returns randomly shuffled, slightly modified data and is for development only; the Professional point forecast costs 990 € per year and does not include ECMWF.
- **Use:** not for the advisor; the free key would give fake numbers.

### How the advisor uses the data (rule set, to validate with the city)
1. **Tree class** from the register or estimate: `young` (in city care period, 0–3/5 years), `establishing` (about 4–12 years), `mature`.
2. **Trigger** only for `establishing` trees: no significant rain (e.g. < 5 mm) for 7+ days and/or soil moisture below a threshold and/or 7-day ET0 above a threshold, plus a species factor from KLAM.
3. **Amount** from official guidance, not from our own model: about 50–100 L per session, once or twice a week, slowly (see 05).
4. **Split** the amount into 10 L shares among the community (max 30 people per tree): "This week the young lime 80 m away needs 100 L. Your share: one 10 L bucket, this evening."
5. **Mature trees:** no watering advice. Instead: check the leaves, report damage, keep the tree pit clean.
6. **Safety:** extreme heat or wind gust warning pauses gatherings (see 08).
