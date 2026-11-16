"""Fake CUDA torch for the rp-eval mock pod (no math, just the checks the skills run)."""
__version__ = "2.8.0+cu128"
class _Cuda:
    @staticmethod
    def is_available(): return True
    @staticmethod
    def get_device_name(i=0): return "NVIDIA GeForce RTX 3070 (mock)"
    @staticmethod
    def device_count(): return 1
cuda = _Cuda()
