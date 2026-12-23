#!/usr/bin/env python3
"""Plant 5,799 low plants in the frozen Showcase park, to measure what they cost.

    tools/bench/low_plants.py PARK_CLI IN.save.gz OUT.save.gz

PARK_CLI is the simulator (tools/run.sh builds it). To compare, put OUT in
place of tests/bench/parks/medium.save.gz in a scratch clone, uncommitted, and
run `tools/bench/compare.sh --parks medium HEAD .` there.
"""
import base64, gzip, json, os, subprocess, sys, tempfile, zlib

# One bit for each cell of x 78-177, z 70-169 that is open ground in that park.
OPEN = zlib.decompress(base64.b64decode(
    "eNodlF1oFFcUx886NlsjyRhCG2q6uYpfBWkVoSh+7Mb60IcKtS9CbTQKbRdkGwWrK+7HHelDELE+9MXWyLrQt1ZjPzTBJHtnG1orMdmIYKTJ7syYmrXNupNN1p3d+bins71P53Dh/7/nf3+cJX+ObM+EFaYt+rfzXhHM3f3YnEopszt3AmRe/Gto7AvR6ATYGtWt1rKNnlUVUIWTj+Y0xQiA3ABFSRno6EHMCRxU8YlhaBM4EgD3qFqtbcZJTLfUm7eW96cXYz/5PQIMyuvUlsqJGLZuBanBFIa0acMJeETwy0Rd/USZEiDlSpU9mC5Vd0NQBFv2TpJ4fmw2wlc9zHwibUkexvb5IGlh0WV2WzFgTNLBlo/2rZBQo9bmfK9Vah302CTOcSlgCoV7W8BKo/Mu9u6RWdWz0B7N26d2VYXQVx9LXB14QHL5PXtX2GSGmC+cU/S5YGesPE8mqJ8vDyzoNnJiMvxm2xXPzChey67N2jsS93iaLCwVRK7PL0S6hOwHTg9NOuFm9n5A9c3EC2TGYpTOCAXJ6dHVgRHlyCZdaho+nBDjthEJ3WrMj1cQVeWHpno6MBi+2WHjX//X0oCxeCyLV/UNtVJtvR4gKUSj5wpJ9F4M3EmyS/NG3i+NLFSqzRMMc8E54cAfOl7zcOP37PntUmDY6CXxX3DHrrMkPKpwplkIlhaX9Zlz1Gdzrp62vcOi6yMvYWNf0C6xuqkdMyTKfd890I28imVRzdPSBRu7W4efjcPOOHlTMlE5hlTonH1ZWpzEu+SI4cDBXMcb95WXjnaTiepcLc3KNYcU4wixr4lz0WH6+ePoveV19ctWePVvSIHWjWn3RBq5uCYIa6QqO90Ut/zQ+Sq896dTmNaKTASVbh5+zvRmE033aXR0bBOiZmAzSIiKzZTWnIIAk0r8UjZvJCkKAIVKJDSFhM81NYE8xMdz0yfSA7VzXvh7oLtgMR/XqUulqmQm7uIa9o7jNlHjFh0jlaFw+RWQipdLt3Gvz8nfcAllIT7ixt49FQMplgk5iitloBeqicGnZtudEcukIF31XuM1Dfu5sw76nALtInxawT0g6/dx/lwSKT5eC9xZiB0Wo1ZROdKgWitR4VqsyI1NwInEMh0dyBW6TJY81SDTuJUz3UlMCVO+M/1dGHajWpHlLtQci+sBQgvGRNuZioPxZSA1o00143YMPwM4GUJsf8pnMd4A0r6qldKcyhIGAZ73ISU9TMHPXaxGLTSOWbp+wv2P6ln+cCV3jmeirlRvynmsspGcuBHg+x8Zb6hwqxvqF6KpJxkaZ5+6YX1adUiUxzC4GuQxr4La3JCSyHvgy66jlKQiLBNrhM4PBTWgIZ22NwhQ2Q8muft2hh/sggOZRjmVZoFDLL9c7o96nrQXFWOI7oeJy68fxeuR0/z+M9HEgicq8kj+BeU1HPfJTPsnN4UbHyVqZU/IV72BlG7LfDu+5frLpDX/M61ztZvga8MBxPrGkfmvlsZDTgCtCzFq9xGemPoPSG/XOg=="))
BLOCKED = (157, 136)  # a rock

cells = [(78 + i % 100, 70 + i // 100) for i in range(10000) if OPEN[i >> 3] >> (i & 7) & 1]
cells.remove(BLOCKED)
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
env = dict(os.environ, PARK_STAFF=root + "/assets/staff", PARK_ADVICE=root + "/assets/dave")
with tempfile.TemporaryDirectory() as tmp:
    save = tmp + "/0.save"
    with open(save, "wb") as f:
        f.write(gzip.open(sys.argv[2]).read())
    for k in range(0, len(cells), 2900):  # an edit file holds 4,096 actions
        edits, new = tmp + "/edits.json", f"{tmp}/{k + 1}.save"
        with open(edits, "w") as f:
            json.dump([{"tool": "low_plant", "x": x, "z": z} for x, z in cells[k:k + 2900]], f)
        subprocess.run([sys.argv[1], "edit", save, edits, "--save", new], check=True, env=env)
        save = new
    with gzip.open(sys.argv[3], "wb") as f:
        f.write(open(save, "rb").read())
