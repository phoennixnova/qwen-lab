def add(a, b):
    return a + b

def subtract(a, b):
    return a - b

def multiply(a, b):
    return a * b

def divide(a, b):
    """Divide a by b, raising ValueError if b is zero."""
    if b == 0:
<<<<<<< HEAD
        raise ValueError("Cannot divide by zero: b must be non-zero")
=======
        raise ValueError("Division by zero is undefined")
>>>>>>> cd7bd59 (fix: Clarify divide-by-zero message to 'Division by zero is undefined')
    return a / b
