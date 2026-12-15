"""Errors an adapter reports to the application, with stable codes."""


class AdapterError(Exception):
    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code  # a section 14 error category
