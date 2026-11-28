[out:json][timeout:600][maxsize:1073741824][bbox:47.950,11.150,48.420,12.000];
(
  way[highway~"^(motorway|trunk|primary|secondary|tertiary|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link|residential|unclassified|living_street|pedestrian)$"];
  way[railway~"^(rail|light_rail|subway)$"][!tunnel];
  way[waterway~"^(river|canal|stream)$"];
  way[natural=water]; relation[natural=water];
  way[waterway=riverbank];
  way[leisure~"^(park|garden|golf_course|pitch)$"]; relation[leisure=park];
  way[landuse~"^(forest|grass|meadow|recreation_ground|cemetery|allotments|village_green|farmland)$"]; relation[landuse~"^(forest|grass|meadow|recreation_ground|cemetery)$"];
  way[natural~"^(wood|scrub)$"]; relation[natural=wood];
);
out geom qt;
