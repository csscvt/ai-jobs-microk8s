# Capture 3 : on charge le CSV avec pandas (dans notre image Docker)
import pandas as pd

df = pd.read_csv("data/ai_jobs_market_2025_2026.csv")
print("Taille (lignes, colonnes) :", df.shape)
print("Valeurs manquantes :", int(df.isna().sum().sum()))
print()
print("Salaire par categorie :")
print(df.groupby("job_category")["annual_salary_usd"].agg(["count", "mean", "median"]).round(0).sort_values("mean", ascending=False))
print()
print("Teletravail possible (%) :", round(df["is_remote_friendly"].mean() * 100, 1))
