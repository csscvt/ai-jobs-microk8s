# analytics.py
# Ici on fait tous les calculs avec pandas.
# Le CSV est lu UNE seule fois au demarrage (pas a chaque requete).

import os
import pandas as pd

CSV_PATH = os.getenv("CSV_PATH", "/app/data/ai_jobs_market_2025_2026.csv")

df = pd.read_csv(CSV_PATH)


def filtrer(country=None, category=None):
    """Garde seulement les lignes du pays / de la categorie choisis."""
    data = df
    if country:
        data = data[data["country"] == country]
    if category:
        data = data[data["job_category"] == category]
    return data


def kpis(data):
    """Les chiffres principaux du dashboard."""
    if data.empty:
        return {"jobs": 0, "avg_salary": None, "median_salary": None,
                "demand_score": None, "remote_pct": None, "llm_pct": None,
                "growth_pct": None}
    return {
        "jobs": int(len(data)),
        "avg_salary": round(float(data["annual_salary_usd"].mean()), 2),
        "median_salary": round(float(data["annual_salary_usd"].median()), 2),
        "demand_score": round(float(data["demand_score"].mean()), 1),
        "remote_pct": round(float(data["is_remote_friendly"].mean() * 100), 2),
        "llm_pct": round(float(data["is_llm_role"].mean() * 100), 2),
        # ajoute en v1.1 : croissance moyenne de la demande sur un an
        "growth_pct": round(float(data["demand_growth_yoy_pct"].mean()), 1),
    }


def offres_par_pays(data, n=10):
    """Nombre d'offres par pays (les n premiers)."""
    s = data["country"].value_counts().head(n)
    return [{"label": k, "value": int(v)} for k, v in s.items()]


def salaire_par_categorie(data):
    """Salaire moyen par famille de poste, du + payé au - payé."""
    s = data.groupby("job_category")["annual_salary_usd"].mean().sort_values(ascending=False)
    return [{"label": k, "value": round(float(v))} for k, v in s.items()]


def top_competences(data, n=10):
    """Les competences sont separees par des | dans le CSV, donc on les decoupe."""
    s = data["required_skills"].str.split("|").explode().str.strip().value_counts().head(n)
    return [{"label": k, "value": int(v)} for k, v in s.items()]


def llm_vs_autres(data):
    """Compare les postes LLM aux autres (nb d'offres + salaire moyen)."""
    res = []
    for flag, nom in [(1, "Rôles LLM"), (0, "Autres rôles")]:
        part = data[data["is_llm_role"] == flag]
        res.append({
            "label": nom,
            "jobs": int(len(part)),
            "avg_salary": round(float(part["annual_salary_usd"].mean())) if len(part) else None,
        })
    return res


def tableau(data, n=15):
    """Les offres les mieux payees pour le tableau de resultats."""
    cols = ["job_title", "job_category", "country", "city",
            "experience_level", "remote_work", "annual_salary_usd", "demand_score"]
    top = data.sort_values("annual_salary_usd", ascending=False).head(n)
    return top[cols].to_dict(orient="records")


def listes_filtres():
    return sorted(df["country"].unique()), sorted(df["job_category"].unique())
