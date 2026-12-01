#!/bin/bash
# Reads over adb what the notebook (or a VM) would do with files, and prints it.
# Reads only: it asks Android's package service which app answers; it starts nothing.
#
#     filescheck.sh ADDRESS[:PORT]         (VM: localhost)
#
# A good state: "Files" and "Gallery" in the list of apps, every question answered by the
# app named in its label, and no answer by ...frameworkpackagestubs (the car's stand-ins,
# which only say that there is no app) or by ...CarResolverActivity (a question to the
# user which app to use) except where the label says so.
set -u
dev="${1:?usage: filescheck.sh ADDRESS[:PORT]}"
[[ "$dev" == *:* ]] || dev="$dev:5555"
a() { adb -s "$dev" "$@" < /dev/null; }
who() { a shell "cmd package resolve-activity --user 10 --brief $* | tail -1" | tr -d '\r'; }

echo "build:                       $(a shell getprop ro.build.date)"
echo "in the list of apps:"
a shell 'cmd package query-activities --user 10 --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER' \
    | tr -d '\r ' | grep -E 'documentsui|glimpse|aperture|recorder' | sed 's/^/    /'
echo "who answers (user 10):"
echo "    open the storage (Files):          $(who -a android.intent.action.VIEW -t vnd.android.document/root -d content://com.android.externalstorage.documents/root/primary)"
echo "    open a folder (Files):             $(who -a android.intent.action.VIEW -t vnd.android.document/directory -d content://com.android.externalstorage.documents/document/primary%3ADCIM)"
echo "    show downloads (Files):            $(who -a android.intent.action.VIEW_DOWNLOADS)"
echo "    pick a file for an app (Files):    $(who -a android.intent.action.OPEN_DOCUMENT -t "'*/*'" -c android.intent.category.OPENABLE)"
echo "    a picture (Gallery):               $(who -a android.intent.action.VIEW -t image/jpeg -d content://media/external/images/media/1)"
echo "    a video (Gallery):                 $(who -a android.intent.action.VIEW -t video/mp4 -d content://media/external/video/media/1)"
echo "    the camera's last picture (Gallery): $(who -a android.provider.action.REVIEW -t image/jpeg -d content://media/external/images/media/1)"
echo "    a sound file (music player):       $(who -a android.intent.action.VIEW -t audio/x-wav -d content://media/external/audio/media/1)"
# An app that asks with the general type "audio/*" gets every app that lists any audio type;
# the Gallery lists two (stream playlists) and outranks the music player. The Recorder's
# list asked that way until its patch 0002 (2026-11-19) and opened an empty Gallery.
echo "    \"any sound\", audio/* (the Gallery, by its playlist types; the Recorder must not ask this way): $(who -a android.intent.action.VIEW -t "'audio/*'" -d content://media/external/audio/media/1)"
echo "    a text file (HTML viewer):         $(who -a android.intent.action.VIEW -t text/plain -d content://media/external/file/1)"
echo "    a PDF (nothing in the image):      $(who -a android.intent.action.VIEW -t application/pdf -d content://media/external/file/1)"
echo "    an APK (package installer):        $(who -a android.intent.action.VIEW -t application/vnd.android.package-archive -d content://media/external/file/1)"
echo "the gallery's permissions:"
a shell 'dumpsys package org.lineageos.glimpse' | grep -E 'android.permission.(READ_MEDIA_IMAGES|READ_MEDIA_VIDEO|ACCESS_MEDIA_LOCATION): granted' | awk '!seen[$0]++' | sed 's/^ */    /'
echo "storage Android has mounted:"
a shell 'sm list-volumes all' | tr -d '\r' | sed 's/^/    /'
echo "the user's files (user 10), by folder:"
a shell 'su 0 sh -c "cd /data/media/10 2>/dev/null && find . -type f -not -path \"./Android/*\" | sed -E \"s|/[^/]*$||\" | sort | uniq -c"' | tr -d '\r' | sed 's/^/    /'
