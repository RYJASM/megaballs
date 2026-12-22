"""Prepare every instrument (trim, tune, level) and print what was found. Run: python tools/music/instruments.py [names]"""
import concurrent.futures as cf, sys
import band

def one(n):
    try:
        return band.build(n)
    except Exception as e:
        return f"{n}: FAILED {type(e).__name__} {e}"

if __name__ == "__main__":
    names = sys.argv[1:] or [*band.PITCHED, *band.KIT]
    with cf.ProcessPoolExecutor(6) as ex:
        for r in ex.map(one, names):
            print(r, flush=True)
