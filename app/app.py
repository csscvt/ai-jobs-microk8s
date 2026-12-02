# app.py - le petit site web (Flask)
# Routes :
#   /            -> le dashboard (page HTML)
#   /api/stats   -> les stats en JSON (filtres ?country=...&category=...)
#   /health      -> pour que Kubernetes sache si l'appli va bien

import os
import socket

from flask import Flask, jsonify, request, render_template

import analytics as an

app = Flask(__name__)

# le nom du pod et du noeud sont donnes par Kubernetes (variables d'env)
POD = os.getenv("POD_NAME", socket.gethostname())
NODE = os.getenv("NODE_NAME", "local")
TITRE = os.getenv("APP_TITLE", "AI Jobs Market Dashboard")
VERSION = os.getenv("APP_VERSION", "1.0")


# fichier "interrupteur" pour le test T6 : si /tmp/ko existe, /health repond 503
# (on le cree a la main avec kubectl exec pour simuler une appli pas prete)
FICHIER_KO = "/tmp/ko"


@app.get("/health")
def health():
    if os.path.exists(FICHIER_KO):
        return jsonify(status="ko", pod=POD, node=NODE), 503
    return jsonify(status="ok", pod=POD, node=NODE), 200


@app.get("/api/stats")
def stats():
    country = request.args.get("country") or None
    category = request.args.get("category") or None
    data = an.filtrer(country, category)
    res = an.kpis(data)
    res["filters"] = {"country": country, "category": category}
    res["pod"] = POD
    res["node"] = NODE
    return jsonify(res)


@app.get("/")
def index():
    country = request.args.get("country") or None
    category = request.args.get("category") or None
    data = an.filtrer(country, category)
    pays, categories = an.listes_filtres()
    return render_template(
        "index.html",
        titre=TITRE, version=VERSION, pod=POD, node=NODE,
        country=country, category=category,
        pays=pays, categories=categories,
        k=an.kpis(data),
        par_pays=an.offres_par_pays(data) if not data.empty else [],
        par_cat=an.salaire_par_categorie(data) if not data.empty else [],
        skills=an.top_competences(data) if not data.empty else [],
        llm=an.llm_vs_autres(data),
        lignes=an.tableau(data),
    )


if __name__ == "__main__":
    # pour tester en local sans gunicorn
    app.run(host="0.0.0.0", port=8000, debug=True)
