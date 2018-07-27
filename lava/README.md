# Generate the LAVA job definitions to test a software build

Each Android software build must pass the following Android test suites:
- CTS, the [Compatibility Test Suite](https://source.android.com/compatibility/cts/);
- GMS, the Google Mobile Services Test Suite;
- STS, the Security Test Suite.

These suites are automated testing harnesses to ensure compatibility and
correct behaviour of Android software build. More information is available on
[the CTS page](https://source.android.com/compatibility/cts/). GTS and STS are
not publicly available.

This tool aims at generating ready-to-use
[LAVA](https://www.linaro.org/engineering/projects/lava/) job definitions to
execute the test suites and obtain final results without operator intervention.
LAVA (Linaro Automated Validation Architecture) is "an automated testing system
\[...\] which delivers the device automation and result collection" that we use
to validate software builds on many device configurations.

Since all the test suites mentioned above are based on the
[Trade Federation continuous test framework (TradeFed)](https://source.android.com/devices/tech/test_infra/tradefed/),
they share a common template (`templates/multinode-tradefed-xts.yaml`) that is
configured per test suite.


## Requirements

- Python 3


## How to use

    $ virtualenv -p python3 .venv
    $ . ./.venv/bin/activate
    $ pip install -r requirements.txt
    $ ./generate-lava-jobs --output-directory 18.09.1-jobs 18.09.1-gms-26bdb2b5
