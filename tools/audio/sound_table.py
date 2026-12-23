"""Adds or updates rows of assets/audio/sound_library.tres without touching the others.

(generate_sounds.py rewrites the whole table from its own list and would drop rows added since.)
"""
import os
import re

TABLE = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "sound_library.tres")


def register(sid, path, bus, volume_db, loop, pitch_variation=0.0, max_distance=40.0, unit_size=8.0):
    with open(TABLE) as f:
        text = f.read()
    ext = '[ext_resource type="AudioStream" path="%s" id="w%s"]\n' % (path, sid)
    row = ('[sub_resource type="Resource" id="%s"]\nscript = ExtResource("def")\nid = "%s"\nstream = ExtResource("w%s")\n'
           'bus = &"%s"\nvolume_db = %s\npitch_variation = %s\nloop = %s\nmax_distance = %s\nunit_size = %s\n\n'
           % (sid, sid, sid, bus, volume_db, pitch_variation, "true" if loop else "false", max_distance, unit_size))
    text = re.sub(r'\[ext_resource [^\n]*id="w%s"\]\n' % re.escape(sid), "", text)
    text = re.sub(r'\[sub_resource type="Resource" id="%s"\]\n.*?\n\n' % re.escape(sid), "", text, flags=re.S)
    text = text.replace(', SubResource("%s")' % sid, "")
    at = text.index("\n[sub_resource")
    text = text[:at] + ext + text[at:] if text[at - 1] == "\n" else text[:at] + "\n" + ext + text[at:]
    at = text.index("[resource]\n")
    text = text[:at] + row + text[at:]
    end = text.rindex("])")
    text = text[:end] + ', SubResource("%s")' % sid + text[end:]
    with open(TABLE, "w") as f:
        f.write(text)
