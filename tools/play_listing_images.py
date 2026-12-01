"""يرفع صور صفحة المتجر فقط (لقطات الهاتف + الصورة المميزة + الأيقونة) ثم يحفظ التعديل.
لا ينشئ ولا ينقل أي إصدار. الاستخدام: python tools/play_listing_images.py <مجلد الصور>
"""
import glob
import json
import os
import sys

from google.oauth2 import service_account
from googleapiclient.discovery import build
from googleapiclient.http import MediaFileUpload

PACKAGE = "com.qareepdf.reader"


def main():
    folder = sys.argv[1]
    lang = os.environ.get("LISTING_LANG") or "ar"
    creds = service_account.Credentials.from_service_account_info(
        json.loads(os.environ["PLAY_SERVICE_ACCOUNT_JSON"]),
        scopes=["https://www.googleapis.com/auth/androidpublisher"])
    edits = build("androidpublisher", "v3", credentials=creds, cache_discovery=False).edits()
    edit_id = edits.insert(packageName=PACKAGE, body={}).execute()["id"]
    langs = [l["language"] for l in edits.listings().list(packageName=PACKAGE, editId=edit_id).execute().get("listings", [])]
    if lang not in langs:
        default = edits.details().get(packageName=PACKAGE, editId=edit_id).execute()["defaultLanguage"]
        print(f"Language '{lang}' not in listings {langs}; using default '{default}'")
        lang = default
    imgs = edits.images()

    def replace(kind, files):
        imgs.deleteall(packageName=PACKAGE, editId=edit_id, language=lang, imageType=kind).execute()
        for f in files:
            imgs.upload(packageName=PACKAGE, editId=edit_id, language=lang, imageType=kind,
                        media_body=MediaFileUpload(f, mimetype="image/png")).execute()
        print(f"{kind}: {len(files)} uploaded")

    shots = sorted(glob.glob(os.path.join(folder, "screenshot_*.png")))
    if not 2 <= len(shots) <= 8:
        sys.exit(f"::error::Expected 2-8 screenshots, found {len(shots)}")
    replace("phoneScreenshots", shots)
    replace("featureGraphic", [os.path.join(folder, "feature_graphic_1024x500.png")])
    replace("icon", [os.path.join(folder, "icon_512.png")])
    edits.commit(packageName=PACKAGE, editId=edit_id).execute()
    print(f"Listing images committed for '{lang}'.")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print("::error::" + str(e).replace("\n", " ")[:900])
        sys.exit(1)
