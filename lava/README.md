# Generate LAVA job definitions to test a software build

`generate-lava-jobs` aims at generating ready-to-use
[LAVA](https://www.linaro.org/engineering/projects/lava/) job definitions to
execute build test suites and obtain final results without operator
intervention. LAVA (Linaro Automated Validation Architecture) is "an automated
testing system \[...\] which delivers the device automation and result
collection" that we use to validate software builds on many device
configurations.

Job definitions for the following Google test suites are generated:

- CTS, the [Compatibility Test Suite](https://source.android.com/compatibility/cts/);
- GTS, the Google Mobile Services Test Suite;
- STS, the Security Test Suite.

These suites are automated testing harnesses to ensure compatibility and correct
behavior of Android software builds. More information is available on [the CTS
page](https://source.android.com/compatibility/cts/). GTS and STS are not
publicly available.

Since all test suites mentioned above are based on the [Trade Federation
continuous test framework
(TradeFed)](https://source.android.com/devices/tech/test_infra/tradefed/), they
share a common template (`templates/multinode-tradefed-xts.yaml`) that is
configured per test suite.

Additionally, following Fairphone-internal test suites are supported:

- Sanity Check, a quick build validation test;
- Upgrade Path Test Suite, that validates (OTA) upgrade paths using Sanity
  Check.


## Requirements

- Python 3


## How to use

    $ virtualenv -p python3 .venv
    $ . ./.venv/bin/activate
    $ pip install -r requirements.txt
    $ ./generate-lava-jobs --output-directory 18.09.1-jobs 18.09.1-gms-26bdb2b5

## Submitting jobs to LAVA

LAVA implements an [XML-RPC API](https://validation.linaro.org/api/help/) for
controlling the LAVA scheduler, fetching results and more. `lava-tool` provides
command line access to many of these API functions, including submitting jobs.
It is available in the Ubuntu and Debian repositories. Don't use the pip
version, it has not been maintained for some time. Version 0.24 or later should
work fine.

    $ apt install lava-tool

Set up lava-tool's access to the API:

1. Assuming your LAVA host address is `https://lavahost/` and your user name is
    `lavauser`.
2. Create an API authentication token in LAVA on `https://lavahost/api/tokens/`.
3. Add an authentication endpoint to lava-tool for your LAVA host. It will
    prompt you for the access token.

        $ lava-tool auth-add https://lavauser@lavahost/RPC2/

Finally use that endpoint to submit YAML job definitions:

    $ lava-tool submit-job https://lavauser@lavahost/RPC2/ 18.09.1-jobs/multinode-tradefed-cts-appsecurityhost.yaml
