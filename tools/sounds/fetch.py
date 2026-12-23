"""Downloads the recordings listed in recordings.csv into raw/."""
import csv
import os
import urllib.request
from concurrent.futures import ThreadPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__))
URL = "https://huggingface.co/datasets/Fhrozen/FSD50k/resolve/main/clips/{}/{}.wav"


def get(row):
    path = f"{HERE}/raw/{row['number']}.wav"
    if not os.path.exists(path):
        data = urllib.request.urlopen(URL.format(row["set"], row["number"]), timeout=60).read()
        with open(path, "wb") as f: f.write(data)


if __name__ == "__main__":
    os.makedirs(f"{HERE}/raw", exist_ok=True)
    rows = list(csv.DictReader(open(f"{HERE}/recordings.csv", encoding="utf-8")))
    with ThreadPoolExecutor(8) as ex: list(ex.map(get, rows))
    print(len(rows), "recordings in raw/")
