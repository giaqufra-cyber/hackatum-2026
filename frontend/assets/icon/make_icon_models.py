"""Spring tree models for the app icon: no weather (no sun/clouds), no blossoms."""
import sys
sys.path.insert(0, ".")
from app import app
from db import Tree
import scripts.stylize as st
st._spring_ground_flowers = lambda *a, **k: None   # no ground flowers
st._seasonal_accent = lambda *a, **k: None       # no blossoms or candles in the crown
out = sys.argv[1]
with app.app_context():
    for genus in ["Acer platanoides", "Tilia", "Aesculus", "Platanus", "Carpinus"]:
        for t in Tree.query.filter(Tree.type.like(genus + "%")).limit(3).all():
            name = f"{genus.split()[0].lower()}_{t.id}"
            open(f"{out}/plain_{name}.glb", "wb").write(st.build_stylized_glb(t, "high", True, season="spring"))
            print(name)
