import pandas as pd

REQUIRED_COLUMNS = {"date", "description", "amount", "type"}

def read_transactions_csv(file_path: str) -> list[dict]:
    frame = pd.read_csv(file_path)
    missing = REQUIRED_COLUMNS - set(frame.columns.str.lower())
    if missing:
        raise ValueError(f"CSV is missing required columns: {', '.join(sorted(missing))}")
    frame.columns = [column.lower() for column in frame.columns]
    return frame.to_dict(orient="records")
