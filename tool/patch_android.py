# Legacy zip ke android scaffolding mein Kotlin plugin purana hai;
# fresh dependencies (package_info_plus) us par internal compiler error deti hain.
# CI mein Kotlin plugin 2.0.21 par bump karo + minSdk 23 set karo.
import os
import re

KOTLIN = '2.0.21'

for path in ['android/settings.gradle', 'android/settings.gradle.kts',
             'android/build.gradle', 'android/build.gradle.kts']:
    if not os.path.exists(path):
        continue
    s = open(path).read()
    orig = s
    # Groovy: id 'org.jetbrains.kotlin.android' version '1.9.0'
    # Kotlin DSL: id("org.jetbrains.kotlin.android") version "1.9.0"
    s = re.sub(r"(org\.jetbrains\.kotlin\.android[^\n]*?version\s*['\"])[^'\"]+(['\"])",
               r'\g<1>' + KOTLIN + r'\g<2>', s)
    s = re.sub(r"(kotlin_version\s*=\s*['\"])[^'\"]+(['\"])",
               r'\g<1>' + KOTLIN + r'\g<2>', s)
    s = re.sub(r"(org\.jetbrains\.kotlin:kotlin-gradle-plugin:)[^'\"]+",
               r'\g<1>' + KOTLIN, s)
    if s != orig:
        open(path, 'w').write(s)
        print('patched kotlin in', path)
    else:
        print('no kotlin version found in', path)
    print(open(path).read())

for path in ['android/app/build.gradle', 'android/app/build.gradle.kts']:
    if not os.path.exists(path):
        continue
    s = open(path).read()
    orig = s
    s = re.sub(r'minSdkVersion\s+\d+', 'minSdkVersion 23', s)
    s = re.sub(r'minSdk\s*=\s*\d+', 'minSdk = 23', s)
    s = re.sub(r'minSdk\s+flutter\.minSdkVersion', 'minSdk 23', s)
    s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 23', s)
    if s != orig:
        open(path, 'w').write(s)
        print('patched minSdk in', path)
