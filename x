#!/usr/bin/env python3

from pathlib import Path
import shutil
from duct import Output, cmd, Expression
from hashlib import sha256
from tempfile import NamedTemporaryFile
from jinja2 import Template
import click
from multiprocessing.pool import ThreadPool
import watchfiles
from multiprocessing import Process

#  -------------------- Helpers --------------------


class BuildError(Exception):
    def __init__(self, component: str, exit_code: int, build_output: str) -> None:
        super().__init__("building failed")

        self.component = component
        self.exit_code = exit_code
        self.build_output = build_output

    def echo(self) -> None:
        from click import style as s

        click.echo(
            s("\nFailed to build ", fg="red", bold=True)
            + s(self.component, fg="red", bold=True, underline=True)
            + s(f":\nStatus: {self.exit_code}", fg="red", bold=True)
            + s("\nStderr:\n", fg="red", bold=True)
            + s(self.build_output),
        )


def run_cmd(cmd: Expression, component: str) -> Output:
    ouptut = cmd.stderr_capture().unchecked().run()
    if ouptut.status != 0:
        raise BuildError(component, ouptut.status, ouptut.stderr.decode("utf-8"))
    return ouptut


def write_with_hash(dst_name: str, dst_ext: str, contents: bytes) -> Path:
    hasher = sha256()
    hasher.update(contents)
    hash = hasher.hexdigest()

    name = f"{dst_name}-{hash}.{dst_ext}"
    name = Path(name)

    target(name).write_bytes(contents)

    return name


# -------------------- Paths --------------------


def root(path: str | Path) -> Path:
    return Path(__file__).parent.joinpath(path)


def src(path: str | Path) -> Path:
    return root("src").joinpath(path)


def target(path: str | Path) -> Path:
    return root("target").joinpath(path)


def new_tmp(*args, **kwargs) -> Path:
    return Path(NamedTemporaryFile(*args, **kwargs).name)


# -------------------- Build --------------------


def clean_target():
    t = target("")
    if t.exists():
        shutil.rmtree(t)
    t.mkdir(parents=True)


def build_tailwind() -> Path:
    click.secho("Building tailwind...", bold=True)

    c = cmd("tailwindcss", "--minify", "--input", src("style.css")).stdout_capture()
    out = run_cmd(c, "tailwind").stdout

    return write_with_hash("style", "css", out)


def build_elm(release: bool) -> Path:
    click.secho("Building elm...", bold=True)

    elm_js = new_tmp(suffix=".js")

    c = cmd(
        "elm",
        "make",
        src("Main.elm"),
        "--output",
        elm_js,
        "--optimize" if release else "--debug",
    ).stdout_to_stderr()
    run_cmd(c, "elm")

    c = (
        cmd(
            "uglifyjs",
            "--compress",
            "pure_funcs=[F2,F3,F4,F5,F6,F7,F8,F9,A2,A3,A4,A5,A6,A7,A8,A9],pure_getters,keep_fargs=false,unsafe_comps,unsafe",
        )
        .stdin_path(elm_js)
        .pipe(
            cmd(
                "uglifyjs",
                "--mangle",
            )
        )
        .stdout_capture()
    )
    out = run_cmd(c, "elm").stdout

    return write_with_hash("elm", "js", out)


def build_js() -> Path:
    click.secho("Building js...", bold=True)

    return write_with_hash("main", "js", src("main.js").read_bytes())


def write_index(style_css: Path, main_js: Path, elm_js: Path):
    click.secho("Building index.html...", bold=True)

    template = Template(src("index.html").read_text())

    data = template.render(
        {
            "style_css": Path("/") / style_css,
            "main_js": Path("/") / main_js,
            "elm_js": Path("/") / elm_js,
        }
    )

    target("index.html").write_text(data)


def build_all(release: bool):
    clean_target()

    pool = ThreadPool()
    elm_js_fut = pool.apply_async(build_elm, (release,))
    main_js_fut = pool.apply_async(build_js)
    style_css_fut = pool.apply_async(build_tailwind)

    write_index(
        style_css=style_css_fut.get(),
        main_js=main_js_fut.get(),
        elm_js=elm_js_fut.get(),
    )


def just_run():
    click.secho("Running a server...", bold=True)
    cmd("caddy", "run").dir(root("")).run()


def build_and_run(release: bool):
    try:
        build_all(release=release)
        just_run()
    except BuildError as e:
        e.echo()
        exit(1)
    except KeyboardInterrupt:
        click.secho("Exiting...", bold=True)
        exit(0)


def watch(release: bool):
    click.secho("Watching...", bold=True)

    paths = [root("src"), root("Caddyfile"), root("elm.json"), root("x")]
    watcher = watchfiles.watch(*paths)

    while True:
        p = Process(target=build_and_run, args=[release])
        p.start()

        next(watcher)

        p.kill()
        p.join()


# -------------------- Cli --------------------


@click.group()
def cli():
    pass


@cli.command("build")
@click.option("--release", "-r", is_flag=True)
def cli_build(release: bool):
    build_all(release=release)


@cli.command("run")
@click.option("--release", "-r", is_flag=True)
def cli_run(release: bool):
    build_all(release=release)
    just_run()


@cli.command("watch")
@click.option("--release", "-r", is_flag=True)
def cli_watch(release: bool):
    watch(release)


if __name__ == "__main__":
    cli()
