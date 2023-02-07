import os


def exec_command(command, quiet=False):
    if quiet:
        command = f"( {command} ) 1>/dev/null 2>/dev/null"
    return os.system(command)
