# pour lancer les tests en local : CSV_PATH=data/ai_jobs_market_2025_2026.csv pytest
import os, sys
ici = os.path.dirname(__file__)
sys.path.insert(0, os.path.join(ici, "..", "app"))
os.environ.setdefault("CSV_PATH", os.path.join(ici, "..", "data", "ai_jobs_market_2025_2026.csv"))
