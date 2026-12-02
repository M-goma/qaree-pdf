"""ينقل إصدارًا موجودًا على Google Play إلى مسار اختبار آخر (افتراضيًا: الاختبار المغلق alpha)."""
import json
import os
import sys

from google.oauth2 import service_account
from googleapiclient.discovery import build

PACKAGE = "com.qareepdf.reader"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    version = os.environ["PROMOTE_VERSION_CODE"]
    target = os.environ.get("PROMOTE_TRACK", "alpha")
    info = json.loads(os.environ["PLAY_SERVICE_ACCOUNT_JSON"])
    creds = service_account.Credentials.from_service_account_info(
        info, scopes=["https://www.googleapis.com/auth/androidpublisher"])
    edits = build("androidpublisher", "v3", credentials=creds, cache_discovery=False).edits()
    edit_id = edits.insert(packageName=PACKAGE, body={}).execute()["id"]

    tracks = edits.tracks().list(packageName=PACKAGE, editId=edit_id).execute().get("tracks", [])
    for t in tracks:
        rel = [f"{r.get('status')}:{','.join(r.get('versionCodes', []))}" for r in t.get("releases", [])]
        print(f"Before - track {t['track']}: {' | '.join(rel) or '-'}")
    if not any(version in r.get("versionCodes", []) for t in tracks for r in t.get("releases", [])):
        raise SystemExit(f"Version code {version} is not on any track yet")

    with open(os.path.join(ROOT, "distribution/whatsnew/whatsnew-ar"), encoding="utf-8") as f:
        notes = f.read().strip()
    body = {
        "track": target,
        "releases": [{
            "versionCodes": [version],
            "status": "completed",
            "releaseNotes": [{"language": "ar", "text": notes}],
        }],
    }
    try:
        edits.tracks().update(packageName=PACKAGE, editId=edit_id, track=target, body=body).execute()
        edits.commit(packageName=PACKAGE, editId=edit_id).execute()
        print(f"Version {version} is now on track '{target}' (Google may review it first).")
    except Exception as e:
        # تطبيق لم يُنشر بعد: جوجل تسمح فقط بمسودة، ويرسلها صاحب الحساب للمراجعة من Play Console
        if "draft app" not in str(e):
            raise
        edit_id = edits.insert(packageName=PACKAGE, body={}).execute()["id"]
        body["releases"][0]["status"] = "draft"
        edits.tracks().update(packageName=PACKAGE, editId=edit_id, track=target, body=body).execute()
        edits.commit(packageName=PACKAGE, editId=edit_id).execute()
        print(f"DRAFT: version {version} was added to track '{target}' as a draft. "
              "Open Play Console > Testing > Closed testing to review and roll it out.")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print("::error::" + str(e).replace("\n", " ")[:900])
        sys.exit(1)
