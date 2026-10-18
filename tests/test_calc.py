import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))
from calc import add, subtract, divide


def test_add():
    assert add(2, 3) == 5

def test_subtract():
    assert subtract(5, 3) == 2

def test_divide():
    assert divide(6, 2) == 3

def test_divide_by_zero():
    try:
        divide(5, 0)
        assert False, "Expected ValueError"
    except ValueError as e:
        assert str(e) == "Division by zero is undefined"
