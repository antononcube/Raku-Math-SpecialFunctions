use v6.d;

unit module Math::SpecialFunctions::Native;

use NativeCall;

# 1. Cross-platform C math library resolution
my constant LIBM = $*VM.osname eq 'mswin32' ?? 'ucrtbase' !! 'm';

sub c-expm1(num64) returns num64 is native(LIBM) is symbol('expm1') { * }
sub c-log1p(num64) returns num64 is native(LIBM) is symbol('log1p') { * }

# 2. Real number candidates (delegates to fast, exact C libm)
multi sub expm1(Real $x --> Num) is export {
    c-expm1($x.Num)
}

multi sub log1p(Real $x --> Num) is export {
    c-log1p($x.Num)
}

# 3. Complex number candidates (numerically stable across all quadrants)
multi sub expm1(Complex $z --> Complex) is export {
    my ($x, $y) = $z.re, $z.im;

    # For |z| << 1, use Taylor series to avoid catastrophic cancellation:
    # e^z - 1 ≈ z + z²/2 + z³/6 + z⁴/24
    if abs($x) < 1e-5 && abs($y) < 1e-5 {
        my $z2 = $z * $z;
        return $z + $z2 / 2 + ($z2 * $z) / 6 + ($z2 * $z2) / 24;
    }

    # Expand e^(x + iy) - 1 = (e^x - 1)cos(y) + (cos(y) - 1) + i * e^x * sin(y)
    # Use cos(y) - 1 = -2 * sin²(y / 2) to prevent cancellation when y is small
    my $expm1-x = c-expm1($x);
    my $sin-half-y = sin($y / 2);
    my $cosm1-y = -2 * $sin-half-y * $sin-half-y;

    my $re = $expm1-x * cos($y) + $cosm1-y;
    my $im = exp($x) * sin($y);
    Complex.new($re, $im)
}

multi sub log1p(Complex $z --> Complex) is export {
    my ($x, $y) = $z.re, $z.im;

    # For |z| << 1, use Taylor series: log(1 + z) ≈ z - z²/2 + z³/3 - z⁴/4
    if abs($x) < 1e-5 && abs($y) < 1e-5 {
        my $z2 = $z * $z;
        return $z - $z2 / 2 + ($z2 * $z) / 3 - ($z2 * $z2) / 4;
    }

    # Real part: 0.5 * log((1 + x)² + y²) = 0.5 * log1p(2x + x² + y²)
    # Imaginary part: atan2(y, 1 + x)
    my $re = 0.5 * c-log1p(2 * $x + $x * $x + $y * $y);
    my $im = atan2($y, 1 + $x);
    Complex.new($re, $im)
}