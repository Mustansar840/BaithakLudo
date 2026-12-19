# Generates lib/firebase_options.dart from android/app/google-services.json
# (legacy zip mein firebase_options.dart nahi tha, sirf google-services.json tha)
import json
import os
import sys

src = 'android/app/google-services.json'
dst = 'lib/firebase_options.dart'
if os.path.exists(dst):
    print('firebase_options.dart already exists')
    sys.exit(0)
if not os.path.exists(src):
    print('google-services.json missing, cannot generate firebase_options')
    sys.exit(0)

d = json.load(open(src))
p = d['project_info']
c = d['client'][0]
api_key = c['api_key'][0]['current_key']
app_id = c['client_info']['mobilesdk_app_id']
sender = p['project_number']
project = p['project_id']
bucket = p.get('storage_bucket', '')
db_url = p.get('firebase_url', '')

tpl = """// Generated in CI from android/app/google-services.json
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return android;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return android;
      default:
        return android;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: '%s',
    appId: '%s',
    messagingSenderId: '%s',
    projectId: '%s',
DBLINEBUCKETLINE  );
}
""" % (api_key, app_id, sender, project)
tpl = tpl.replace('DBLINE', ("    databaseURL: '%s',\n" % db_url) if db_url else '')
tpl = tpl.replace('BUCKETLINE', ("    storageBucket: '%s',\n" % bucket) if bucket else '')

open(dst, 'w').write(tpl)
print('firebase_options.dart generated for project', project)
