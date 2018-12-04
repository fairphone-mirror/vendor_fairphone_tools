import os


def exec_command(command, quiet=False):
    if quiet:
        command = "( {command} ) 1>/dev/null 2>/dev/null".format(
            command=command
        )
    return os.system(command)
