#!/usr/bin/env python3

from pathlib import Path
import shutil
from duct import cmd, Expression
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


def run_cmd(cmd: Expression, component: str) -> None:
    res = cmd.stderr_capture().unchecked().run()

    if res.status != 0:
        raise BuildError(component, res.status, res.stderr.decode("utf-8"))


class OutFile:
    def __init__(self, src_path: Path, dst_name: str, dst_ext: str) -> None:
        self.src_path_: Path = src_path
        self.dst_name_ = dst_name
        self.dst_ext_ = dst_ext
        self.hash_ = self.calc_hash_()

        shutil.copy(self.src_path_, self.dst_path_())

    def calc_hash_(self) -> str:
        hasher = sha256()
        hasher.update(self.src_path_.read_bytes())
        return hasher.hexdigest()

    def dst_path_(self) -> Path:
        return target(self.filename())

    def filename(self) -> Path:
        name = f"{self.dst_name_}-{self.hash_}.{self.dst_ext_}"
        return Path(name)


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


def build_tailwind() -> OutFile:
    click.secho("Building tailwind...", bold=True)

    out = new_tmp()

    c = cmd(
        "tailwindcss", "--minify", "--input", src("style.css"), "--output", out
    ).stdout_to_stderr()
    run_cmd(c, "tailwind")

    return OutFile(out, "style", "css")


def build_elm(release: bool) -> OutFile:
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

    out = new_tmp()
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
        .stdout_path(out)
    )
    run_cmd(c, "elm")

    return OutFile(out, "elm", "js")


def build_js() -> OutFile:
    click.secho("Building js...", bold=True)

    return OutFile(src("main.js"), "main", "js")


def write_index(style_css: OutFile, main_js: OutFile, elm_js: OutFile):
    click.secho("Building index.html...", bold=True)

    template = Template(src("index.html").read_text())

    data = template.render(
        {
            "style_css": Path("/") / style_css.filename(),
            "main_js": Path("/") / main_js.filename(),
            "elm_js": Path("/") / elm_js.filename(),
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
