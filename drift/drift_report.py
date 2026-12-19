"""Lab 5: an Evidently data-drift report on deliberately shifted requests.

    pip install -r requirements-mlops.txt            # evidently is in there
    python -m src.train.train                        # once, so models/model.joblib exists
    python -m drift.drift_report                     # score with the local model
    python -m drift.drift_report --api http://127.0.0.1:8080   # or send every request through the live service
    python -m drift.drift_report --no-shift          # control run: same distribution, expect (almost) no drift

Reference: 500 customers from the training data (churn_v1.csv), scored by the model.
Current:   500 other customers after a deliberate, realistic shift:
             - a price rise: monthly_charges x 1.25 + 10
             - a sign-up campaign: 60% of requests are brand-new (tenure 0-5) month-to-month fiber customers
             - a network outage: every customer makes about 2 more support calls
Output (open the HTML in a browser):
    drift/report/drift_report.html   the Evidently report
    drift/report/drift_report.json   the same numbers, machine-readable
    drift/report/reference.csv, current.csv   the exact rows compared
"""

import argparse
import json
import os
import urllib.request
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
from evidently import DataDefinition, Dataset, Report
from evidently.presets import DataDriftPreset

from src import schema
from src.train.train import DATA_FILE

OUT = Path("drift/report")
PREDICTION = "churn_probability"
N = 500
SEED = 7


def shift(df: pd.DataFrame, rng: np.random.Generator) -> pd.DataFrame:
    """The deliberate shift. Values stay inside the API's validation ranges, so every request is accepted."""
    out = df.copy()
    n = len(out)
    out["monthly_charges"] = (out["monthly_charges"] * 1.25 + 10).clip(upper=1000).round(2)
    new = rng.random(n) < 0.6
    out.loc[new, "tenure_months"] = rng.integers(0, 6, int(new.sum()))
    out.loc[new, "contract"] = "month-to-month"
    out.loc[new, "internet_service"] = "fiber"
    out["support_calls"] = (out["support_calls"] + rng.poisson(2, n)).clip(upper=50)
    return out


def score_local(X: pd.DataFrame) -> np.ndarray:
    model = joblib.load(Path(os.getenv("MODEL_DIR", "models")) / "model.joblib")
    return model.predict_proba(X[schema.FEATURES])[:, 1].round(3)


def score_api(X: pd.DataFrame, url: str) -> np.ndarray:
    """POST every row to /predict, exactly like a client. These requests also show up on the dashboard."""
    scores = []
    for row in X[schema.FEATURES].to_dict(orient="records"):
        body = json.dumps(row, default=lambda v: v.item()).encode()
        req = urllib.request.Request(f"{url.rstrip('/')}/predict", data=body, headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=10) as resp:
            scores.append(json.loads(resp.read())["churn_probability"])
    return np.array(scores)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--api", help="base URL of the running service, e.g. http://localhost:8080")
    parser.add_argument("--no-shift", action="store_true", help="control run: current data is not shifted")
    args = parser.parse_args()

    rng = np.random.default_rng(SEED)
    df = schema.validate(pd.read_csv(DATA_FILE))[schema.FEATURES]
    reference = df.sample(N, random_state=SEED)
    current = df.drop(reference.index).sample(N, random_state=SEED + 1)
    if not args.no_shift:
        current = shift(current, rng)

    def score(X: pd.DataFrame) -> np.ndarray:
        return score_api(X, args.api) if args.api else score_local(X)

    reference = reference.assign(**{PREDICTION: score(reference)}).reset_index(drop=True)
    current = current.assign(**{PREDICTION: score(current)}).reset_index(drop=True)

    definition = DataDefinition(
        numerical_columns=schema.NUMERIC + [PREDICTION],
        categorical_columns=schema.CATEGORICAL,
    )
    report = Report([DataDriftPreset()])
    snapshot = report.run(
        current_data=Dataset.from_pandas(current, data_definition=definition),
        reference_data=Dataset.from_pandas(reference, data_definition=definition),
    )

    OUT.mkdir(parents=True, exist_ok=True)
    snapshot.save_html(str(OUT / "drift_report.html"))
    try:
        (OUT / "drift_report.json").write_text(snapshot.json())
        metrics = snapshot.dict().get("metrics", [])
    except AttributeError:  # a different Evidently API version: the HTML report above is what matters
        metrics = []
    reference.to_csv(OUT / "reference.csv", index=False)
    current.to_csv(OUT / "current.csv", index=False)

    print(f"Reference: {len(reference)} rows from {DATA_FILE}.  Current: {len(current)} rows, "
          f"{'NOT shifted (control)' if args.no_shift else 'deliberately shifted'}.  Scored by "
          f"{args.api or 'the local model'}.\n")
    summary = pd.DataFrame(
        {
            "reference mean": reference[schema.NUMERIC + [PREDICTION]].mean(),
            "current mean": current[schema.NUMERIC + [PREDICTION]].mean(),
        }
    ).round(3)
    print(summary.to_string())
    for col in schema.CATEGORICAL:
        ref_share = reference[col].value_counts(normalize=True).round(2).to_dict()
        cur_share = current[col].value_counts(normalize=True).round(2).to_dict()
        print(f"\n{col}\n  reference {ref_share}\n  current   {cur_share}")

    print("\nEvidently results:")
    for metric in metrics:
        name = metric.get("metric_id") or metric.get("metric_name") or metric.get("id")
        print(f"  {name}: {metric.get('value')}")
    print(f"\nReport written to {OUT / 'drift_report.html'}")


if __name__ == "__main__":
    main()
