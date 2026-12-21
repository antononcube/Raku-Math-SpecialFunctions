use v6.d;

unit module Math::SpecialFunctions::Native;

use NativeCall;

# 1. Cross-platform C math library resolution
my constant LIBM =
    $*VM.osname eq 'mswin32' ?? 'ucrtbase'
    !! $*VM.osname eq 'linux' ?? ('m', v6)
    !! 'm';

sub c-expm1(num64) returns num64 is native(LIBM) is symbol('expm1') { * }
sub c-log1p(num64) returns num64 is native(LIBM) is symbol('log1p') { * }

# Probe both symbols together, once per process. The lock also protects the
# initial probe when the first calls arrive concurrently from different threads.
my Lock $native-lock .= new;
my Bool $native-checked = False;
my Bool $native-available = False;

sub native-available(--> Bool) {
    $native-lock.protect: {
        unless $native-checked {
            $native-available = so try {
                c-expm1(0e0);
                c-log1p(0e0);
                True
            };
            $native-checked = True;
        }
        $native-available
    }
}

# Compensated series avoid cancellation in exp(x) - 1 and log(1 + x) near zero.
sub raku-expm1(Num $x --> Num) {
    return $x if $x == 0e0 || $x.isNaN;
    return exp($x) - 1e0 if $x.abs >= 0.5e0;

    my num $sum = $x;
    my num $term = $x;
    my num $correction = 0e0;
    my int $n = 1;
    loop {
        $n++;
        $term *= $x / $n;
        my num $add = $term - $correction;
        my num $next = $sum + $add;
        $correction = ($next - $sum) - $add;
        $sum = $next;
        last if $term == 0e0 || $term.abs <= $sum.abs * 1e-17;
    }
    $sum
}

sub raku-log1p(Num $x --> Num) {
    return $x if $x == 0e0 || $x.isNaN || $x == Inf;
    return -Inf if $x == -1e0;
    return NaN if $x < -1e0;

    if $x.abs < 0.5e0 {
        my num $sum = $x;
        my num $term = $x;
        my num $correction = 0e0;
        my int $n = 1;
        loop {
            $n++;
            $term *= -$x;
            my num $part = $term / $n;
            my num $add = $part - $correction;
            my num $next = $sum + $add;
            $correction = ($next - $sum) - $add;
            $sum = $next;
            last if $part == 0e0 || $part.abs <= $sum.abs * 1e-17;
        }
        return $sum;
    }

    # Correct for rounding in 1 + x before taking the logarithm.
    my num $u = 1e0 + $x;
    log($u) + ($x - ($u - 1e0)) / $u
}

multi sub expm1(Real $x --> Num) is export {
    my Num $value = $x.Num;
    native-available() ?? c-expm1($value) !! raku-expm1($value)
}

multi sub log1p(Real $x --> Num) is export {
    my Num $value = $x.Num;
    native-available() ?? c-log1p($value) !! raku-log1p($value)
}

# 3. Complex number candidates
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
    my $expm1-x = expm1($x);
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
    my $re = 0.5 * log1p(2 * $x + $x * $x + $y * $y);
    my $im = atan2($y, 1 + $x);
    Complex.new($re, $im)
}
