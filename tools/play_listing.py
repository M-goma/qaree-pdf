"""ينشر صفحة المتجر على Google Play: الاسم، والوصفين، والأيقونة، والصورة المميزة، ولقطات الشاشة."""
import json
import os
import sys

from google.oauth2 import service_account
from googleapiclient.discovery import build
from googleapiclient.http import MediaFileUpload

PACKAGE = "com.qareepdf.reader"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read().strip()


def main():
    info = json.loads(os.environ["PLAY_SERVICE_ACCOUNT_JSON"])
    creds = service_account.Credentials.from_service_account_info(
        info, scopes=["https://www.googleapis.com/auth/androidpublisher"])
    api = build("androidpublisher", "v3", credentials=creds, cache_discovery=False)
    edits = api.edits()
    edit_id = edits.insert(packageName=PACKAGE, body={}).execute()["id"]
    lang = edits.details().get(packageName=PACKAGE, editId=edit_id).execute()["defaultLanguage"]
    print("Default listing language:", lang)

    body = {
        "language": lang,
        "title": read("distribution/listing/title.txt"),
        "shortDescription": read("distribution/listing/short.txt"),
        "fullDescription": read("distribution/listing/full.txt"),
    }
    edits.listings().update(packageName=PACKAGE, editId=edit_id, language=lang, body=body).execute()
    print("Texts updated:", body["title"])

    imgs = edits.images()

    def replace(kind, files):
        imgs.deleteall(packageName=PACKAGE, editId=edit_id, language=lang, imageType=kind).execute()
        for f in files:
            imgs.upload(packageName=PACKAGE, editId=edit_id, language=lang, imageType=kind,
                        media_body=MediaFileUpload(os.path.join(ROOT, f), mimetype="image/png")).execute()
        print(f"{kind}: {len(files)} uploaded")

    replace("icon", ["store/play/icon_512.png"])
    replace("featureGraphic", ["store/play/feature_graphic_1024x500.png"])
    replace("phoneScreenshots", [f"store/play/screenshot_{i}.png" for i in range(1, 9)])

    edits.commit(packageName=PACKAGE, editId=edit_id).execute()
    print("Store listing committed (Google may review it before it goes live).")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # رسالة واضحة في سجل GitHub
        print("::error::" + str(e).replace("\n", " ")[:900])
        sys.exit(1)
